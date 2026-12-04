import Foundation

// MARK: - Sync and backup status line

/// The one status line at the top of Settings › Sync and backup: a dot, a
/// bold line, a grey line and at most one fix. It is the only place on the
/// page a sync or backup problem shows, one at a time, most urgent first.
/// Pure, so every state is tested without a view (`SyncBackupStatusTests`).
nonisolated struct SyncBackupStatus: Equatable, Sendable {
    /// The dot's color, or a spinner while something runs.
    enum Tone: Equatable, Sendable {
        case good, neutral, warning, problem, busy
    }

    /// The one fix the line offers.
    enum Action: Equatable, Sendable {
        /// Back Up Now.
        case backUp
        /// Try Again after a backup that didn't work: backs up again.
        case retryBackup
        /// Try Again after sync stopped: Sync Now.
        case retrySync
    }

    let tone: Tone
    let title: String
    let detail: String
    var action: Action?
    /// 0...1 while a backup or restore runs; nil otherwise.
    var progress: Double?

    var actionTitle: String? {
        switch action {
        case .backUp: return "Back Up Now"
        case .retryBackup, .retrySync: return "Try Again"
        case nil: return nil
        }
    }

    // MARK: - Inputs

    /// What the line is decided from.
    struct Inputs: Equatable, Sendable {
        // Sync
        /// The "Sync with iCloud" switch.
        var syncSwitchOn = true
        /// Whether this launch opened the store with iCloud.
        var syncRunning = true
        var health: CloudKitHealthCheck.SyncHealth = .healthy
        var isNetworkAvailable = true
        /// CloudKit says no iCloud account is signed in.
        var isSignedOut = false
        /// An outstanding refusal says the guide's iCloud storage is full.
        var iCloudFull = false
        /// A store's mirroring stopped this session.
        var syncStopped = false
        /// The plain words for a sync that's running behind (the store's own
        /// message), when there are any.
        var warningMessage: String?
        /// Sync was switched on but couldn't start at launch.
        var syncCouldNotStart = false
        var lastSync: Date?

        // Backup
        /// 0...1 while Back Up Now runs, else 0.
        var backupProgress: Double = 0
        /// 0...1 while a restore (or reading one) runs, else 0.
        var restoreProgress: Double = 0
        var lastBackup: Date?
        /// Why the last Back Up Now didn't work.
        var backupFailure: String?
        /// When this device's automatic backups started failing (nil while
        /// they work or are off).
        var automaticBackupsFailingSince: Date?
        /// The warning a backup just saved during a first download carries.
        var backupWarning: String?

        var now = Date()
    }

    /// A backup this many days old asks for a fresh one, as the status rows'
    /// `SettingsAttention.backupStaleAfterDays` does.
    static let backupOldAfterDays = 7

    // MARK: - Deciding

    static func make(_ input: Inputs, calendar: Calendar = .current) -> SyncBackupStatus {
        running(input)
            ?? switchStatus(input, calendar: calendar)
            ?? syncProblem(input)
            ?? backupProblem(input, calendar: calendar)
            ?? syncActivity(input, calendar: calendar)
            ?? synced(input, calendar: calendar)
    }

    /// A backup or restore under way.
    private static func running(_ input: Inputs) -> SyncBackupStatus? {
        if isRunning(input.restoreProgress) {
            return SyncBackupStatus(
                tone: .busy, title: "Restoring… \(percent(input.restoreProgress))",
                detail: "Keep the app open for a moment.", progress: input.restoreProgress
            )
        }
        if isRunning(input.backupProgress) {
            return SyncBackupStatus(
                tone: .busy, title: "Backing up… \(percent(input.backupProgress))",
                detail: "Keep the app open for a moment.", progress: input.backupProgress
            )
        }
        return nil
    }

    /// The switch says one thing and this launch another, or sync is off.
    /// Never "on" while the switch says off.
    private static func switchStatus(_ input: Inputs, calendar: Calendar) -> SyncBackupStatus? {
        if input.syncSwitchOn != input.syncRunning {
            if input.syncSwitchOn && input.syncCouldNotStart {
                return SyncBackupStatus(
                    tone: .warning, title: "Sync couldn't start",
                    detail: "Check that you're signed in to iCloud and online, then quit and reopen "
                        + "Cosmic Daybook. Your notebook is safe on this device."
                )
            }
            let onOff = input.syncSwitchOn ? "on" : "off"
            return SyncBackupStatus(
                tone: .neutral, title: input.syncSwitchOn ? "Sync is waiting to start" : "Sync is still on",
                detail: "Sync turns \(onOff) when you quit and reopen Cosmic Daybook."
            )
        }
        guard !input.syncSwitchOn else { return nil }
        // Sync off: backups are the other copy.
        let failed = input.backupFailure != nil || input.automaticBackupsFailingSince != nil
        return SyncBackupStatus(
            tone: failed || backupIsOld(input, calendar: calendar) ? .warning : .neutral,
            title: "Only on this device",
            detail: "Backups are your other copy. " + lastBackupSentence(input, calendar: calendar),
            action: failed ? .retryBackup : .backUp
        )
    }

    /// Sync stopped, iCloud full, or signed out: worst first.
    private static func syncProblem(_ input: Inputs) -> SyncBackupStatus? {
        var isError = false
        if case .error = input.health { isError = true }
        if input.iCloudFull { return iCloudFullStatus }
        if input.syncStopped || isError {
            return SyncBackupStatus(
                tone: .problem, title: "Sync has stopped",
                detail: "Your notebook is safe on this device. If it keeps happening, see Advanced.",
                action: .retrySync
            )
        }
        if input.isSignedOut {
            return SyncBackupStatus(
                tone: .warning, title: "Not signed in to iCloud",
                detail: "Your notebook is safe on this device. Sign in to sync again."
            )
        }
        return nil
    }

    /// Back Up Now, or this device's automatic backups, didn't work.
    private static func backupProblem(_ input: Inputs, calendar: Calendar) -> SyncBackupStatus? {
        if let failure = input.backupFailure {
            return SyncBackupStatus(
                tone: .warning, title: "Couldn't back up",
                detail: sentence(failure) + " Your notebook isn't affected.",
                action: .retryBackup
            )
        }
        if let since = input.automaticBackupsFailingSince {
            let when = calendar.isDate(since, inSameDayAs: input.now)
                ? "The last automatic backup didn't work."
                : "Automatic backups haven't worked since \(since.formatted(date: .long, time: .omitted))."
            return SyncBackupStatus(
                tone: .warning, title: "Couldn't back up",
                detail: when + " Your notebook isn't affected.",
                action: .retryBackup
            )
        }
        return nil
    }

    /// Running behind, offline, not known yet, or syncing now.
    private static func syncActivity(_ input: Inputs, calendar: Calendar) -> SyncBackupStatus? {
        switch input.health {
        case .warning:
            let message = input.warningMessage.map(sentence)
                ?? "Sync is still working, but it's slower than usual or had a hiccup."
            let safe = "Your notebook is safe on this device."
            return SyncBackupStatus(
                tone: .warning, title: "iCloud sync is having trouble",
                detail: message.hasSuffix(safe) ? message : message + " " + safe
            )
        case .offline:
            return offlineStatus
        case .unknown:
            return SyncBackupStatus(
                tone: .neutral, title: "Checking iCloud…", detail: backupPhrase(input, calendar: calendar)
            )
        case .syncing:
            return SyncBackupStatus(
                tone: .busy, title: "Syncing…",
                detail: "Sending your latest changes. " + sentence(backupPhrase(input, calendar: calendar))
            )
        case .healthy, .error:
            return input.isNetworkAvailable ? nil : offlineStatus
        }
    }

    /// Synced: the backup decides the rest.
    private static func synced(_ input: Inputs, calendar: Calendar) -> SyncBackupStatus {
        let syncLine = input.lastSync.map { "Synced \(relative($0, now: input.now, calendar: calendar))" }
            ?? "Synced with iCloud"
        if input.lastBackup == nil {
            return SyncBackupStatus(
                tone: .neutral, title: "Synced with iCloud",
                detail: "\(syncLine) · No backup yet", action: .backUp
            )
        }
        if backupIsOld(input, calendar: calendar) {
            return SyncBackupStatus(
                tone: .neutral, title: "Synced with iCloud",
                detail: "\(syncLine) · \(lastBackupSentence(input, calendar: calendar, period: false))",
                action: .backUp
            )
        }
        if let warning = input.backupWarning {
            return SyncBackupStatus(tone: .neutral, title: "Backed up just now", detail: warning)
        }
        return SyncBackupStatus(
            tone: .good, title: "Your notebook is safe",
            detail: "\(syncLine) · \(backupPhrase(input, calendar: calendar))"
        )
    }

    private static let offlineStatus = SyncBackupStatus(
        tone: .neutral, title: "Offline",
        detail: "Your changes are saved on this device and will sync when you're back online."
    )

    private static let iCloudFullStatus = SyncBackupStatus(
        tone: .warning, title: "iCloud storage is full",
        detail: "Your notebook is safe on this device, but changes aren't reaching your other devices."
    )

    // MARK: - Words

    private static func isRunning(_ progress: Double) -> Bool { progress > 0 && progress < 1 }

    private static func percent(_ progress: Double) -> String {
        "\(Int((progress * 100).rounded(.down)))%"
    }

    /// Ends `text` with a full stop if it has none.
    private static func sentence(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let last = trimmed.last, !".!?…".contains(last) else { return trimmed }
        return trimmed + "."
    }

    private static func backupIsOld(_ input: Inputs, calendar: Calendar) -> Bool {
        guard let last = input.lastBackup else { return true }
        let days = calendar.dateComponents([.day], from: last, to: input.now).day ?? 0
        return days >= backupOldAfterDays
    }

    /// "Backed up yesterday, 4:10 PM", or "No backup yet".
    static func backupPhrase(_ input: Inputs, calendar: Calendar = .current) -> String {
        guard let last = input.lastBackup else { return "No backup yet" }
        return "Backed up \(relative(last, now: input.now, calendar: calendar))"
    }

    /// "Last backup: 12 days ago." / "No backup yet."
    private static func lastBackupSentence(_ input: Inputs, calendar: Calendar, period: Bool = true) -> String {
        let text = input.lastBackup.map { "Last backup: \(relative($0, now: input.now, calendar: calendar))" }
            ?? "No backup yet"
        return period ? text + "." : text
    }

    /// When something happened, in the line's words: "just now", "5 minutes
    /// ago", "today, 4:10 PM", "yesterday, 4:10 PM", "Tuesday, 4:10 PM",
    /// then "12 days ago".
    static func relative(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "just now" }
        if seconds < 3600 {
            let minutes = Int(seconds / 60)
            return minutes == 1 ? "1 minute ago" : "\(minutes) minutes ago"
        }
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return "today, \(time)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "yesterday, \(time)"
        }
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)
        ).day ?? 0
        if days < 7 {
            return "\(date.formatted(.dateTime.weekday(.wide))), \(time)"
        }
        return "\(days) days ago"
    }
}
