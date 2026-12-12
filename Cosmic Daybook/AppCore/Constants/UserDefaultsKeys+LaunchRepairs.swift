import Foundation

// Keys for the launch repairs changed by the 2026-10-05 data model fixes, in a
// file of their own so parallel work on `UserDefaultsKeys.swift` doesn't
// collide.

nonisolated extension UserDefaultsKeys {
    /// Work ids that check-ins name but no work row has, with when each was first seen
    /// missing (`OrphanStudentGrace`, kind `.checkInWork`). Per store environment, like
    /// `orphanStudentGrace`; Reset Local Cache should clear it with that one.
    static var orphanCheckInGrace: String { CloudKitEnvironment.scoped("DataMigrations.orphanCheckInGrace") }

    /// Set once the one-time repair of notes saved with no scope blob has run and saved
    /// on this device (`DataCleanupService.repairMissingNoteScopeIndex`). Per store
    /// environment; Reset Local Cache clears it, so a fresh download is checked again.
    static var noteScopeIndexRepairDone: String {
        CloudKitEnvironment.scoped("DataMigrations.noteScopeIndexRepairDone")
    }

    /// Retired: set by the old one-time repair of project check-in work saved
    /// with no context type. That repair ran every launch from 2026-11-02, since
    /// a Replace from an older backup can bring the bad rows back (bug hunt
    /// 2026-11-02, #24), and is once per device again under
    /// `projectWorkContextTypeDone`, which every restore clears. Nothing sets this
    /// flag, and Reset Local Cache still clears an old one.
    static var projectWorkContextRepairDone: String {
        CloudKitEnvironment.scoped("DataMigrations.projectWorkContextRepairDone")
    }

    /// Set once the project check-in work repair has run and saved on this device
    /// outside the first download (`DataCleanupService.repairProjectWorkContextTypeIfDue`,
    /// once per device again from 2026-11-27: nothing writes such rows any more). A new
    /// key, not `projectWorkContextRepairDone`, which devices that ran the old one-time
    /// repair still hold. Per store environment; every restore clears it, since an older
    /// backup brings its untyped rows back (`BackupService.forgetLaunchRepairsDone`), and
    /// so does Reset Local Cache.
    static var projectWorkContextTypeDone: String {
        CloudKitEnvironment.scoped("DataMigrations.projectWorkContextTypeDone")
    }

    /// Set once the relink of project sessions an older restore left off their project
    /// has run and saved on this device outside the first download
    /// (`DataCleanupService.relinkUnlinkedProjectSessionsIfDue`). A restore leaves it:
    /// the importer files each session under its project. Per store environment; Reset
    /// Local Cache clears it.
    static var projectSessionRelinkDone: String {
        CloudKitEnvironment.scoped("DataMigrations.projectSessionRelinkDone")
    }

    /// Set once the retired Apple Reminders links on `Reminder` rows have been cleared
    /// and saved on this device outside the first download
    /// (`MigrationRunner.clearRetiredReminderLinksIfDue`). A restore leaves it:
    /// `Reminder` isn't backed up. Per store environment; Reset Local Cache clears it.
    static var retiredReminderLinksCleared: String {
        CloudKitEnvironment.scoped("DataMigrations.retiredReminderLinksCleared")
    }

    /// Set once remade album pages have been starred as their lessons' main files and
    /// saved on this device outside the first download (`RemadePagesStars.runIfDue`,
    /// plan "Library essentials", Step 1). Per store environment; every restore clears
    /// it (a backup can bring back lessons with no main file), and so does Reset Local
    /// Cache.
    static var remadePagesStarsDone: String {
        CloudKitEnvironment.scoped("DataMigrations.remadePagesStarsDone")
    }

    /// Set once every lesson's old single pages file has been moved into its lesson files
    /// on this device (the Mac) outside the first download, with none left to try again
    /// (`PagesSlotMove.runIfDue`, plan "Library essentials", Step 4). Per store
    /// environment; every restore clears it (a backup keeps the old slot's path, so it can
    /// bring one back), and so does Reset Local Cache.
    static var pagesSlotMoveDone: String {
        CloudKitEnvironment.scoped("DataMigrations.pagesSlotMoveDone")
    }

    /// Set once the library's strands have been made as records and saved on this device
    /// outside the first download (`StrandRecordsPass.runIfDue`, schema 26, plan "Library
    /// essentials", Step 3). Per store environment; every restore clears it (a backup from
    /// before format 48 brings back lessons with no strand), and so does Reset Local Cache.
    static var strandRecordsDone: String {
        CloudKitEnvironment.scoped("DataMigrations.strandRecordsDone")
    }

    /// Set once Up next's marks have been copied from iCloud key-value storage into
    /// records and saved on this device outside the first download
    /// (`UpNextMarkRecordsPass.runIfDue`, schema 27, plan "Lessons essentials", step 8).
    /// Per store environment; every restore clears it (a backup from before format 49
    /// has no mark records), and so does Reset Local Cache.
    static var upNextMarkRecordsDone: String {
        CloudKitEnvironment.scoped("DataMigrations.upNextMarkRecordsDone")
    }

    /// Set once the launch pass has carried attendance notes kept as private Notes onto
    /// their records (`AttendanceNoteMove`) and saved on this device outside the first
    /// download (`MigrationRunner.legacyPassesDue`, 2026-12-11: nothing writes such a note
    /// since schema 8). Per store environment; every restore clears it (a backup carries a
    /// note's `attendanceRecordID`), and so does Reset Local Cache.
    static var attendanceNoteMoveDone: String {
        CloudKitEnvironment.scoped("DataMigrations.attendanceNoteMoveDone")
    }

    /// Set once the launch pass has folded the retired completion outcome into work rows'
    /// status (`DataMigrations.mergeWorkCompletionOutcomes`) and saved on this device
    /// outside the first download (`MigrationRunner.legacyPassesDue`, 2026-12-11: nothing
    /// writes an outcome since 2026-10-05). Per store environment; every restore clears it
    /// (an older backup's outcome restores as it is), and so does Reset Local Cache.
    static var workOutcomeMergeDone: String {
        CloudKitEnvironment.scoped("DataMigrations.workOutcomeMergeDone")
    }

    /// Set once the retired practice sessions have been copied into check-ins and saved on
    /// this device outside the first download (`PracticeCheckInCopy.runIfDue`, 2026-12-11:
    /// nothing writes a practice session since Simplify round two). Per store environment;
    /// every restore clears it, and so does Reset Local Cache.
    static var practiceCheckInCopyDone: String {
        CloudKitEnvironment.scoped("DataMigrations.practiceCheckInCopyDone")
    }

    /// When the launch pass's integrity repairs (orphaned students on lessons, a pass
    /// over the whole table) last finished on this device; they run again once it is
    /// seven days old (`MigrationRunner.integrityRepairsDue`). Per store environment;
    /// Reset Local Cache clears it, so a fresh download is checked at once.
    static var integrityRepairsLastRun: String {
        CloudKitEnvironment.scoped("DataMigrations.integrityRepairsLastRun")
    }

    /// How many launches the Keychain refused the retired-keys cleanup
    /// (`RetiredAIKeysCleanup`). Cleared once the cleanup counts as done.
    static let retiredAIKeysRefusals = "Migration.retiredAIKeysRefusals.v1"
}
