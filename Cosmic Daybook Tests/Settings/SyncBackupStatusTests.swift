import Foundation
import Testing
@testable import CosmicDaybook

/// Pins Sync and backup's status line (`SyncBackupStatus`): one problem at a
/// time, worst first, at most one fix, and never "on" while the switch says off.
@Suite("Sync and backup status line")
struct SyncBackupStatusTests {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    /// Thursday 2026-12-03, 10:00 New York.
    private static let now: Date = {
        let parts = DateComponents(year: 2026, month: 12, day: 3, hour: 10)
        return calendar.date(from: parts)!
    }()

    private static func healthy(_ change: (inout SyncBackupStatus.Inputs) -> Void = { _ in }) -> SyncBackupStatus {
        var input = SyncBackupStatus.Inputs(
            lastSync: now.addingTimeInterval(-120),
            lastBackup: now.addingTimeInterval(-3 * 3600),
            now: now
        )
        change(&input)
        return SyncBackupStatus.make(input, calendar: calendar)
    }

    @Test("All good: green, safe, when it last synced and backed up")
    func allGood() {
        let status = Self.healthy()
        #expect(status.tone == .good)
        #expect(status.title == "Your notebook is safe")
        #expect(status.detail.hasPrefix("Synced 2 minutes ago · Backed up today, "))
        #expect(status.action == nil)
    }

    @Test("Backing up and restoring show a bar and say to keep the app open")
    func running() {
        let backingUp = Self.healthy { $0.backupProgress = 0.42 }
        #expect(backingUp.tone == .busy)
        #expect(backingUp.title == "Backing up… 42%")
        #expect(backingUp.progress == 0.42)
        let restoring = Self.healthy { $0.restoreProgress = 0.5; $0.syncStopped = true }
        #expect(restoring.title == "Restoring… 50%", "a restore under way comes before any problem")
        #expect(Self.healthy { $0.backupProgress = 1 }.progress == nil, "a finished backup isn't running")
    }

    @Test("Never 'on' while the switch says off, and the other way round")
    func switchMismatch() {
        let turnedOff = Self.healthy { $0.syncSwitchOn = false }
        #expect(turnedOff.detail == "Sync turns off when you quit and reopen Cosmic Daybook.")
        #expect(!turnedOff.title.contains("safe"))
        let turnedOn = Self.healthy { $0.syncRunning = false }
        #expect(turnedOn.detail == "Sync turns on when you quit and reopen Cosmic Daybook.")
        let failed = Self.healthy { $0.syncRunning = false; $0.syncCouldNotStart = true }
        #expect(failed.title == "Sync couldn't start")
        #expect(failed.detail.contains("quit and reopen Cosmic Daybook"))
    }

    @Test("Sync off: backups are the other copy, orange once the backup is old")
    func syncOff() {
        let fresh = Self.healthy { $0.syncSwitchOn = false; $0.syncRunning = false }
        #expect(fresh.title == "Only on this device")
        #expect(fresh.tone == .neutral)
        #expect(fresh.action == .backUp)
        #expect(fresh.detail.hasPrefix("Backups are your other copy. Last backup: today, "))
        let none = Self.healthy { $0.syncSwitchOn = false; $0.syncRunning = false; $0.lastBackup = nil }
        #expect(none.tone == .warning)
        #expect(none.detail == "Backups are your other copy. No backup yet.")
    }

    @Test("Stopped sync is red with Try Again and points at Advanced")
    func stopped() {
        let status = Self.healthy { $0.syncStopped = true }
        #expect(status.tone == .problem)
        #expect(status.title == "Sync has stopped")
        #expect(status.detail == "Your notebook is safe on this device. If it keeps happening, see Advanced.")
        #expect(status.action == .retrySync)
        #expect(status.actionTitle == "Try Again")
        #expect(Self.healthy { $0.health = .error("x") }.title == "Sync has stopped")
    }

    @Test("A full iCloud says so, ahead of the stop it causes")
    func iCloudFull() {
        let status = Self.healthy { $0.syncStopped = true; $0.iCloudFull = true }
        #expect(status.title == "iCloud storage is full")
        #expect(status.tone == .warning)
        #expect(status.action == nil)
    }

    @Test("Signed out, offline and not known yet")
    func accountAndNetwork() {
        #expect(Self.healthy { $0.isSignedOut = true }.title == "Not signed in to iCloud")
        let offline = Self.healthy { $0.health = .offline }
        #expect(offline.title == "Offline")
        #expect(offline.tone == .neutral)
        #expect(Self.healthy { $0.isNetworkAvailable = false }.title == "Offline")
        let unknown = Self.healthy { $0.health = .unknown }
        #expect(unknown.title == "Checking iCloud…")
        #expect(unknown.tone == .neutral)
    }

    @Test("Running behind keeps the store's words and ends on the notebook being safe")
    func warning() {
        let plain = Self.healthy { $0.health = .warning }
        #expect(plain.title == "iCloud sync is having trouble")
        #expect(plain.detail.hasSuffix("Your notebook is safe on this device."))
        let worded = Self.healthy { $0.health = .warning; $0.warningMessage = "Your notebook can't send changes" }
        #expect(worded.detail == "Your notebook can't send changes. Your notebook is safe on this device.")
    }

    @Test("Syncing shows a spinner and the backup line")
    func syncing() {
        let status = Self.healthy { $0.health = .syncing }
        #expect(status.tone == .busy)
        #expect(status.title == "Syncing…")
        #expect(status.detail.hasPrefix("Sending your latest changes. Backed up today, "))
    }

    @Test("A backup that didn't work is orange with Try Again; sync problems come first")
    func backupFailed() {
        let status = Self.healthy { $0.backupFailure = "Couldn't save the backup. The disk is full" }
        #expect(status.title == "Couldn't back up")
        #expect(status.detail == "Couldn't save the backup. The disk is full. Your notebook isn't affected.")
        #expect(status.action == .retryBackup)
        #expect(Self.healthy { $0.backupFailure = "x"; $0.syncStopped = true }.title == "Sync has stopped")
        let automatic = Self.healthy { $0.automaticBackupsFailingSince = Self.now.addingTimeInterval(-3 * 86_400) }
        #expect(automatic.detail.hasPrefix("Automatic backups haven't worked since "))
    }

    @Test("No backup yet, or an old one, is grey with Back Up Now while sync is fine")
    func backupMissingOrOld() {
        let none = Self.healthy { $0.lastBackup = nil }
        #expect(none.tone == .neutral)
        #expect(none.action == .backUp)
        #expect(none.detail == "Synced 2 minutes ago · No backup yet")
        let old = Self.healthy { $0.lastBackup = Self.now.addingTimeInterval(-12 * 86_400) }
        #expect(old.tone == .neutral)
        #expect(old.detail == "Synced 2 minutes ago · Last backup: 12 days ago")
    }

    @Test("A backup just saved during a first download carries its warning")
    func firstDownloadWarning() {
        let status = Self.healthy {
            $0.lastBackup = Self.now
            $0.backupWarning = AutoBackupManager.firstDownloadWarning
        }
        #expect(status.title == "Backed up just now")
        #expect(status.detail == AutoBackupManager.firstDownloadWarning)
    }

    @Test("Times read as people say them")
    func relativeTimes() {
        let cal = Self.calendar
        let now = Self.now
        #expect(SyncBackupStatus.relative(now.addingTimeInterval(-20), now: now, calendar: cal) == "just now")
        #expect(SyncBackupStatus.relative(now.addingTimeInterval(-60), now: now, calendar: cal) == "1 minute ago")
        #expect(SyncBackupStatus.relative(now.addingTimeInterval(-300), now: now, calendar: cal) == "5 minutes ago")
        #expect(SyncBackupStatus.relative(now.addingTimeInterval(-3 * 3600), now: now, calendar: cal)
            .hasPrefix("today, "))
        #expect(SyncBackupStatus.relative(now.addingTimeInterval(-20 * 3600), now: now, calendar: cal)
            .hasPrefix("yesterday, "))
        #expect(SyncBackupStatus.relative(now.addingTimeInterval(-12 * 86_400), now: now, calendar: cal)
            == "12 days ago")
    }

    @Test("Timed backups run only under Back up automatically")
    func timedBackupsFollowTheMainSwitch() {
        #expect(AutoBackupManager.timedBackupsRun(automaticOn: true, timedOn: true))
        #expect(!AutoBackupManager.timedBackupsRun(automaticOn: false, timedOn: true))
        #expect(!AutoBackupManager.timedBackupsRun(automaticOn: true, timedOn: false))
    }

    @Test("The schedule pickers keep a saved value that isn't one of the usual choices")
    func scheduleChoices() {
        #expect(SyncBackupAdvancedView.choices([1, 4, 8], keeping: 4) == [1, 4, 8])
        #expect(SyncBackupAdvancedView.choices([1, 4, 8], keeping: 5) == [1, 4, 5, 8])
    }
}
