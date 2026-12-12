// MigrationRunner+Schedule.swift
// When the launch pass's steps run: what one pass did, the integrity repairs
// once a week, and a one-time step that saves on its own (plan "Lighter and
// finished 2026-11", items 1 and 2).

import CoreData
import Foundation

extension MigrationRunner {

    // MARK: - What a Pass Did

    /// What one launch pass did, for the log.
    nonisolated struct PassOutcome: Sendable {
        /// Duplicates removed, per model type (what `sweep` returned).
        var duplicatesRemoved: [String: Int] = [:]
        /// How long the integrity repairs took, on launches that ran them.
        var integrityRepairSeconds: TimeInterval?
        /// Whether the integrity repairs finished: they ran (not during the first
        /// download), found students to judge by, and saved what they changed. Only
        /// then is the run recorded (`recordIntegrityRepairs`).
        var integrityRepairsFinished = false
        /// Work rows whose orphaned student references were cleared.
        var workRowsCleaned = 0
        /// The orphan-grace ledger after the pass, when one was passed in.
        var orphanGraceLedger: [String: Date]?
    }

    // MARK: - Integrity Repairs, Weekly

    /// How long the integrity repairs wait after a run that finished: a week.
    nonisolated static let integrityRepairInterval: TimeInterval = 7 * 24 * 60 * 60

    /// Whether this launch runs the integrity repairs (orphaned students on
    /// lessons, a pass over the whole assignment table): when they have never
    /// finished on this device (`lastRun` is nil), when the last run that
    /// finished is `integrityRepairInterval` or more before `now`, or when that
    /// run reads as later than `now` (the clock was set back), which would
    /// otherwise hold them off until the clock caught up. Until 2026-11-27 they
    /// ran on one launch in ten, at random.
    nonisolated static func integrityRepairsDue(lastRun: Date?, now: Date) -> Bool {
        guard let lastRun, lastRun <= now else { return true }
        return now.timeIntervalSince(lastRun) >= integrityRepairInterval
    }

    /// When the integrity repairs last finished on this device, or nil when they never have.
    nonisolated static func integrityRepairsLastRun(in defaults: UserDefaults = .standard) -> Date? {
        defaults.object(forKey: UserDefaultsKeys.integrityRepairsLastRun) as? Date
    }

    /// Records `now` as the integrity repairs' last run when `outcome` says
    /// they finished, and nothing otherwise, so a run cut short by the first
    /// download, an empty student list or a failed save is tried again at the
    /// next launch.
    nonisolated static func recordIntegrityRepairs(
        _ outcome: PassOutcome, in defaults: UserDefaults = .standard, now: Date = Date()
    ) {
        guard outcome.integrityRepairsFinished else { return }
        defaults.set(now, forKey: UserDefaultsKeys.integrityRepairsLastRun)
    }

    // MARK: - Once per Device

    /// Clears the retired Apple Reminders links (`clearRetiredReminderLinks`)
    /// once on this device, from the launch pass, and saves: never while the
    /// first download from iCloud is under way (`FirstDownloadGate`; the
    /// launch pass passes whether the gate is armed), and never on a pass whose
    /// earlier steps left changes they couldn't save. It counts as done only
    /// once its save has gone through.
    ///
    /// Once, not every launch (2026-11-27): only a build from before Simplify
    /// round two writes such a link, a device that updates from one clears
    /// every row in its own first pass, and `Reminder` isn't backed up, so no
    /// restore brings one back. Until then it ran every launch, in case rows
    /// still arrived from such a build.
    ///
    /// Returns how many rows it cleared, or nil when it didn't run or couldn't save.
    @discardableResult
    nonisolated static func clearRetiredReminderLinksIfDue(
        using context: NSManagedObjectContext,
        firstDownloadPending: Bool,
        defaults: UserDefaults = .standard
    ) -> Int? {
        let flag = UserDefaultsKeys.retiredReminderLinksCleared
        guard !firstDownloadPending, !defaults.bool(forKey: flag), !context.hasChanges else { return nil }
        let cleared = clearRetiredReminderLinks(using: context)
        guard !context.hasChanges || context.safeSave() else {
            context.rollback()
            return nil
        }
        defaults.set(true, forKey: flag)
        return cleared
    }

    // MARK: - Legacy Passes Before the Sweep's Save

    /// Which of the launch sweep's legacy passes this launch runs. Both run
    /// before the sweep's one save, never save on their own, and are marked
    /// done only once that save has gone through (`markLegacyPassesDone`).
    nonisolated struct LegacyPasses: Equatable, Sendable {
        /// Attendance notes kept as private Notes join their record (`AttendanceNoteMove`).
        var attendanceNoteMove: Bool
        /// Rows still carrying the retired completion outcome are folded
        /// (`DataMigrations.mergeWorkCompletionOutcomes`).
        var workOutcomeMerge: Bool
    }

    /// The legacy passes not yet done on this device.
    ///
    /// Once per device, and again after each restore and Re-download, not
    /// every launch (2026-12-11): no build since schema 8 writes a Note linked
    /// by `attendanceRecordID`, and none since 2026-10-05 leaves a completion
    /// outcome on a work row (undo and restore fold it as they write). A
    /// device that updates clears what is there in its first pass; an older
    /// backup can bring such rows back, so every restore clears both flags
    /// (`BackupService.launchRepairFlagsClearedByRestore`). Until then both
    /// fetched every launch and almost always found nothing.
    ///
    /// They still run while the first download is under way, as before (they
    /// judge a row by itself, or leave one whose record isn't here), but
    /// aren't counted done until a pass outside it.
    nonisolated static func legacyPassesDue(defaults: UserDefaults = .standard) -> LegacyPasses {
        LegacyPasses(
            attendanceNoteMove: !defaults.bool(forKey: UserDefaultsKeys.attendanceNoteMoveDone),
            workOutcomeMerge: !defaults.bool(forKey: UserDefaultsKeys.workOutcomeMergeDone)
        )
    }

    /// Runs the passes `due` names. Never saves.
    nonisolated static func runLegacyPasses(_ due: LegacyPasses, using context: NSManagedObjectContext) {
        if due.attendanceNoteMove { AttendanceNoteMove.run(using: context) }
        if due.workOutcomeMerge { DataMigrations.mergeWorkCompletionOutcomes(using: context) }
    }

    /// Counts the passes `due` names as done, once the sweep's save has gone
    /// through, unless the first download is under way.
    nonisolated static func markLegacyPassesDone(
        _ due: LegacyPasses, firstDownloadPending: Bool, defaults: UserDefaults = .standard
    ) {
        guard !firstDownloadPending else { return }
        if due.attendanceNoteMove { defaults.set(true, forKey: UserDefaultsKeys.attendanceNoteMoveDone) }
        if due.workOutcomeMerge { defaults.set(true, forKey: UserDefaultsKeys.workOutcomeMergeDone) }
    }
}
