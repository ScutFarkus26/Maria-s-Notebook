import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

// Plan "Lighter and finished 2026-11", items 1 and 2.
//
// Item 2: the integrity repairs (orphaned students on lessons, a pass over the
// whole table) ran on one launch in ten at random. They now run when the last
// run that finished is a week old or more, or there is none, and only a run
// that finished is recorded.
//
// Item 1: three launch repairs whose rows nothing writes any more run once per
// device, each with a done flag set only after its save: project sessions
// relinked to their project, project check-in work typed, and the retired
// Apple Reminders links cleared. A restore clears the work repair's flag (an
// older backup brings that work back untyped); a Re-download clears all three.
// (The project work repair's own once-and-after-restore test is in
// ProjectWorkContextRepairTests.)

@Suite("Launch repairs: integrity weekly, three repairs once per device")
@MainActor
struct LaunchRepairScheduleTests {
    private typealias Fixture = LaunchRepairFixture

    private static let now = Date(timeIntervalSinceReferenceDate: 815_000_000)
    private static let day: TimeInterval = 24 * 60 * 60

    private func isolatedDefaults() throws -> (UserDefaults, String) {
        let suiteName = "LaunchRepairScheduleTests.\(UUID().uuidString)"
        return (try #require(UserDefaults(suiteName: suiteName)), suiteName)
    }

    // MARK: - Item 2: the 7-day rule

    @Test("Integrity repairs are due when they never ran, and a week or more after the last run that finished")
    func integrityRuleByAge() {
        let now = Self.now
        let day = Self.day
        #expect(MigrationRunner.integrityRepairsDue(lastRun: nil, now: now), "never ran")
        #expect(!MigrationRunner.integrityRepairsDue(lastRun: now, now: now), "just ran")
        #expect(!MigrationRunner.integrityRepairsDue(lastRun: now - day, now: now), "a day ago")
        #expect(!MigrationRunner.integrityRepairsDue(lastRun: now - 6 * day, now: now), "six days ago")
        #expect(!MigrationRunner.integrityRepairsDue(lastRun: now - (7 * day - 60), now: now), "a minute short")
        #expect(MigrationRunner.integrityRepairsDue(lastRun: now - 7 * day, now: now), "seven days ago")
        #expect(MigrationRunner.integrityRepairsDue(lastRun: now - 30 * day, now: now), "a month ago")
    }

    @Test("A last run later than now (the clock was set back) counts as due, so a wrong date can't hold them off")
    func integrityRuleFutureDate() {
        #expect(MigrationRunner.integrityRepairsDue(lastRun: Self.now + 60, now: Self.now))
        #expect(MigrationRunner.integrityRepairsDue(lastRun: Self.now + 400 * Self.day, now: Self.now))
    }

    @Test("Only a run that finished is recorded, and the rule reads the date it leaves")
    func onlyFinishedRunsAreRecorded() throws {
        let (defaults, suiteName) = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Ran, but didn't finish (the first download, no students, a failed save).
        var outcome = MigrationRunner.PassOutcome()
        outcome.integrityRepairSeconds = 0.2
        MigrationRunner.recordIntegrityRepairs(outcome, in: defaults, now: Self.now)
        #expect(MigrationRunner.integrityRepairsLastRun(in: defaults) == nil)

        outcome.integrityRepairsFinished = true
        MigrationRunner.recordIntegrityRepairs(outcome, in: defaults, now: Self.now)
        #expect(MigrationRunner.integrityRepairsLastRun(in: defaults) == Self.now)

        // A later launch that didn't run them leaves the date as it was.
        MigrationRunner.recordIntegrityRepairs(MigrationRunner.PassOutcome(), in: defaults, now: Self.now + Self.day)
        let lastRun = MigrationRunner.integrityRepairsLastRun(in: defaults)
        #expect(lastRun == Self.now)
        #expect(!MigrationRunner.integrityRepairsDue(lastRun: lastRun, now: Self.now + 6 * Self.day))
        #expect(MigrationRunner.integrityRepairsDue(lastRun: lastRun, now: Self.now + 7 * Self.day))

        // A Re-download checks the fresh notebook at its first launch.
        CoreDataStack.clearLocalCacheResetFlags(in: defaults)
        #expect(MigrationRunner.integrityRepairsLastRun(in: defaults) == nil)
    }

    @Test("The pass reports the integrity repairs finished only when they ran outside the first download and saved")
    func passReportsFinish() async throws {
        let stack = try CoreDataTestHelpers.makeInMemoryStack()
        try Fixture.seed(stack.viewContext)

        let notAsked = await MigrationRunner.runPass(
            on: stack.newBackgroundContext(), includeIntegrityRepairs: false, firstDownloadPending: false
        ) { _ in [:] }
        #expect(!notAsked.integrityRepairsFinished)

        // Asked for, but skipped while the first download runs: timed, not finished.
        let downloading = await MigrationRunner.runPass(
            on: stack.newBackgroundContext(), includeIntegrityRepairs: true, firstDownloadPending: true
        ) { _ in [:] }
        #expect(downloading.integrityRepairSeconds != nil)
        #expect(!downloading.integrityRepairsFinished)

        let ran = await MigrationRunner.runPass(
            on: stack.newBackgroundContext(), includeIntegrityRepairs: true, firstDownloadPending: false
        ) { _ in [:] }
        #expect(ran.integrityRepairsFinished)
    }

    @Test("With no students to judge by, the integrity repairs don't count as finished")
    func noStudentsIsNotFinished() async throws {
        let stack = try CoreDataTestHelpers.makeInMemoryStack()
        let outcome = await MigrationRunner.runPass(
            on: stack.newBackgroundContext(), includeIntegrityRepairs: true, firstDownloadPending: false
        ) { _ in [:] }
        #expect(outcome.integrityRepairSeconds != nil)
        #expect(!outcome.integrityRepairsFinished)
    }

    // MARK: - Item 1: project sessions, once

    @Test("Project sessions are relinked once; a restore leaves the flag, a Re-download clears it")
    func projectSessionsOnce() throws {
        let (defaults, suiteName) = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let context = try CoreDataTestHelpers.makeContext()
        let project = CDProject(context: context)
        let projectID = try #require(project.id).uuidString
        let first = CDProjectSession(context: context)
        first.projectID = projectID
        #expect(CoreDataTestHelpers.save(context))
        let relink = {
            DataCleanupService.relinkUnlinkedProjectSessionsIfDue(
                using: context, firstDownloadPending: false, defaults: defaults
            )
        }

        #expect(relink() == 1)
        #expect(first.project == project)

        // A session left off its project after that: the next launch leaves it.
        let later = CDProjectSession(context: context)
        later.projectID = projectID
        #expect(CoreDataTestHelpers.save(context))
        #expect(relink() == nil)
        #expect(later.project == nil)

        // The importer links sessions itself, so a restore doesn't ask again.
        BackupService.forgetLaunchRepairsDone(in: defaults)
        #expect(relink() == nil)

        CoreDataStack.clearLocalCacheResetFlags(in: defaults)
        #expect(relink() == 1)
        #expect(later.project == project)
    }

    // MARK: - Item 1: retired reminder links, once

    /// A retired `Reminder` row (no class since Simplify round two), with or
    /// without the Apple Reminders link it mirrored.
    private func reminder(in context: NSManagedObjectContext, linked: Bool) -> NSManagedObject {
        let row = NSEntityDescription.insertNewObject(forEntityName: "Reminder", into: context)
        row.setValue(UUID(), forKey: "id")
        row.setValue("Call the office", forKey: "title")
        if linked {
            row.setValue("ek-1", forKey: "eventKitReminderID")
            row.setValue("cal-1", forKey: "eventKitCalendarID")
        }
        return row
    }

    @Test("Retired reminder links are cleared once; a restore leaves the flag, a Re-download clears it")
    func reminderLinksOnce() throws {
        let (defaults, suiteName) = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let context = try CoreDataTestHelpers.makeContext()
        let first = reminder(in: context, linked: true)
        _ = reminder(in: context, linked: false)
        #expect(CoreDataTestHelpers.save(context))
        let clear = {
            MigrationRunner.clearRetiredReminderLinksIfDue(
                using: context, firstDownloadPending: false, defaults: defaults
            )
        }

        #expect(clear() == 1)
        #expect(first.value(forKey: "eventKitReminderID") == nil)
        #expect(first.value(forKey: "eventKitCalendarID") == nil)
        #expect(!context.hasChanges, "it saves what it cleared")
        #expect(defaults.bool(forKey: UserDefaultsKeys.retiredReminderLinksCleared))

        // A row that arrives with a link later (an older build): the next launch leaves it.
        let later = reminder(in: context, linked: true)
        #expect(CoreDataTestHelpers.save(context))
        #expect(clear() == nil)
        #expect(later.value(forKey: "eventKitReminderID") as? String == "ek-1")

        // `Reminder` isn't backed up, so a restore doesn't ask again.
        BackupService.forgetLaunchRepairsDone(in: defaults)
        #expect(clear() == nil)

        CoreDataStack.clearLocalCacheResetFlags(in: defaults)
        #expect(clear() == 1)
        #expect(later.value(forKey: "eventKitReminderID") == nil)
    }

    @Test("Reminder links wait out the first download and unsaved changes, and aren't counted done meanwhile")
    func reminderLinksWait() throws {
        let (defaults, suiteName) = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let context = try CoreDataTestHelpers.makeContext()
        let row = reminder(in: context, linked: true)
        #expect(CoreDataTestHelpers.save(context))

        #expect(MigrationRunner.clearRetiredReminderLinksIfDue(
            using: context, firstDownloadPending: true, defaults: defaults
        ) == nil)
        CoreDataTestHelpers.seedNote(in: context, body: "Left unsaved by an earlier step.")
        #expect(MigrationRunner.clearRetiredReminderLinksIfDue(
            using: context, firstDownloadPending: false, defaults: defaults
        ) == nil)
        #expect(row.value(forKey: "eventKitReminderID") as? String == "ek-1")
        #expect(!defaults.bool(forKey: UserDefaultsKeys.retiredReminderLinksCleared))
    }

    // MARK: - Item 1: the app's restore

    /// The app's restore (`BackupImporter.restore`) reaches the shared defaults,
    /// so the three flags' values there are put back afterwards. Another suite's
    /// restore can only clear the work flag too, never set one.
    @Test("The app's restore clears the project work repair's flag and leaves the other two")
    func appRestoreClearsOnlyTheWorkFlag() async throws {
        let defaults = UserDefaults.standard
        let keys = [
            UserDefaultsKeys.projectWorkContextTypeDone,
            UserDefaultsKeys.projectSessionRelinkDone,
            UserDefaultsKeys.retiredReminderLinksCleared
        ]
        let before = keys.map { defaults.object(forKey: $0) }
        defer {
            for (key, value) in zip(keys, before) { defaults.set(value, forKey: key) }
        }
        for key in keys { defaults.set(true, forKey: key) }

        let backup = try await BackupRestoreFixtures.makeBackup(bulk: 0)
        defer { backup.store.remove() }
        let target = try CoreDataTestHelpers.makeInMemoryStack()
        _ = try await BackupRestoreFixtures.restore(backup.url, into: target.viewContext, mode: .replace)

        #expect(!defaults.bool(forKey: UserDefaultsKeys.projectWorkContextTypeDone))
        #expect(defaults.bool(forKey: UserDefaultsKeys.projectSessionRelinkDone))
        #expect(defaults.bool(forKey: UserDefaultsKeys.retiredReminderLinksCleared))
    }
}
