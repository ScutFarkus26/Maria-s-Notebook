import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

// 2026-12-11: two launch passes whose rows nothing writes any more ran on
// every launch and almost always found nothing: the move of attendance notes
// kept as private Notes onto their record (nothing writes one since schema 8)
// and the fold of the retired completion outcome (nothing leaves one since
// 2026-10-05). They now run until a pass outside the first download has saved,
// then not again until a restore (a backup can bring such rows back) or a
// Re-download clears their flags.

@Suite("Launch: legacy passes once per device")
@MainActor
struct LegacyLaunchPassesTests {

    private func isolatedDefaults() throws -> (UserDefaults, String) {
        let suiteName = "LegacyLaunchPassesTests.\(UUID().uuidString)"
        return (try #require(UserDefaults(suiteName: suiteName)), suiteName)
    }

    private static let bothDue = MigrationRunner.LegacyPasses(attendanceNoteMove: true, workOutcomeMerge: true)
    private static let noneDue = MigrationRunner.LegacyPasses(attendanceNoteMove: false, workOutcomeMerge: false)

    /// A private Note linked to a day's attendance record, as a build before schema 8 wrote it.
    private func linkedNote(_ body: String, in context: NSManagedObjectContext) throws -> (CDAttendanceRecord, CDNote) {
        let student = CDStudent(context: context)
        student.firstName = "Etty"
        student.lastName = "Example"
        let store = CDAttendanceStore(context: context)
        let record = try #require(try store.ensureRecord(for: student, on: AppCalendar.startOfDay(Date())))
        let note = CDNote(context: context)
        note.body = body
        note.attendanceRecordID = record.id?.uuidString
        return (record, note)
    }

    /// A work row as a build before 2026-09-15 left it: complete, with an outcome.
    private func legacyWork(in context: NSManagedObjectContext) -> CDWorkModel {
        let work = CoreDataTestHelpers.seedWorkModel(in: context, title: "Golden bead addition")
        work.statusRaw = WorkStatus.done.rawValue
        work.completionOutcomeRaw = CompletionOutcome.proficient.rawValue
        return work
    }

    /// One launch's share of the sweep: the passes due, a save, the marks.
    private func launch(
        _ context: NSManagedObjectContext, defaults: UserDefaults, firstDownloadPending: Bool = false
    ) -> MigrationRunner.LegacyPasses {
        let due = MigrationRunner.legacyPassesDue(defaults: defaults)
        MigrationRunner.runLegacyPasses(due, using: context)
        if !context.hasChanges || context.safeSave() {
            MigrationRunner.markLegacyPassesDone(due, firstDownloadPending: firstDownloadPending, defaults: defaults)
        }
        return due
    }

    @Test("Both passes run on a fresh device, then not again once a pass outside the first download has saved")
    func runOnceThenSkip() throws {
        let (defaults, suiteName) = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let context = try CoreDataTestHelpers.makeContext()
        let (record, note) = try linkedNote("Picked up early", in: context)
        let work = legacyWork(in: context)
        #expect(CoreDataTestHelpers.save(context))

        #expect(launch(context, defaults: defaults) == Self.bothDue)
        #expect(record.note == "Picked up early")
        #expect(note.isDeleted || note.managedObjectContext == nil)
        #expect(work.statusRaw == WorkStatus.mastered.rawValue)
        #expect(work.completionOutcomeRaw == nil)
        #expect(!context.hasChanges, "the sweep's save took what they changed")

        // A row like that arriving later is left: nothing current writes one.
        let (_, later) = try linkedNote("Left at noon", in: context)
        let laterWork = legacyWork(in: context)
        #expect(CoreDataTestHelpers.save(context))
        #expect(launch(context, defaults: defaults) == Self.noneDue)
        #expect(!later.isDeleted)
        #expect(laterWork.completionOutcomeRaw == CompletionOutcome.proficient.rawValue)
    }

    @Test("During the first download they still run, but aren't counted done")
    func firstDownloadDoesNotMark() throws {
        let (defaults, suiteName) = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let context = try CoreDataTestHelpers.makeContext()
        let work = legacyWork(in: context)
        #expect(CoreDataTestHelpers.save(context))

        #expect(launch(context, defaults: defaults, firstDownloadPending: true) == Self.bothDue)
        #expect(work.completionOutcomeRaw == nil, "it ran, as it always has during the download")
        #expect(MigrationRunner.legacyPassesDue(defaults: defaults) == Self.bothDue)

        #expect(launch(context, defaults: defaults) == Self.bothDue)
        #expect(MigrationRunner.legacyPassesDue(defaults: defaults) == Self.noneDue)
    }

    @Test("A restore and a Re-download each make both passes look again")
    func restoreAndRedownloadClear() throws {
        let (defaults, suiteName) = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let keys = [UserDefaultsKeys.attendanceNoteMoveDone, UserDefaultsKeys.workOutcomeMergeDone]
        for key in keys {
            #expect(BackupService.launchRepairFlagsClearedByRestore.contains(key))
        }

        MigrationRunner.markLegacyPassesDone(Self.bothDue, firstDownloadPending: false, defaults: defaults)
        #expect(MigrationRunner.legacyPassesDue(defaults: defaults) == Self.noneDue)
        BackupService.forgetLaunchRepairsDone(in: defaults)
        #expect(MigrationRunner.legacyPassesDue(defaults: defaults) == Self.bothDue)

        MigrationRunner.markLegacyPassesDone(Self.bothDue, firstDownloadPending: false, defaults: defaults)
        CoreDataStack.clearLocalCacheResetFlags(in: defaults)
        #expect(MigrationRunner.legacyPassesDue(defaults: defaults) == Self.bothDue)
    }
}
