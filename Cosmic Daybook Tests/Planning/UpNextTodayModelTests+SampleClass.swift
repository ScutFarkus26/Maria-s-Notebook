import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Up next in the Sample Class (plan "Today follow-ups"): it runs there, on
/// every device, with a ledger of its own. Nothing it marks or writes
/// reaches My Class's iCloud key-value marks.
extension UpNextTodayModelTests {

    /// Makes `context` look like the Sample Class's (its coordinator's name).
    func makeSampleClass(_ context: NSManagedObjectContext) throws {
        let coordinator = try #require(context.persistentStoreCoordinator)
        coordinator.name = CoreDataStack.sampleClassroomCoordinatorName
    }

    /// Clears the Sample Class's local suite so runs don't see each other.
    func clearSampleSuite() {
        UserDefaults(suiteName: UpNextLedger.sampleClassSuiteName)?
            .removePersistentDomain(forName: UpNextLedger.sampleClassSuiteName)
    }

    @Test("A Sample Class context gets the Sample Class's own ledger, whatever the ledger was made as")
    func sampleContextSwapsLedger() throws {
        let fixture = try seed()
        #expect(!UpNextLedger.synced.withRecords(in: fixture.context).isSampleClass)
        try makeSampleClass(fixture.context)
        #expect(UpNextLedger.synced.withRecords(in: fixture.context).isSampleClass)
        #expect(UpNextLedger.synced.withPickRecords(in: fixture.context).isSampleClass)
        #expect(UpNextLedger.isSampleClass(fixture.context))
    }

    @Test("A Not ready mark made in the Sample Class stays out of My Class's synced marks")
    func sampleMarkStaysApart() throws {
        clearSampleSuite()
        defer { clearSampleSuite() }
        let fixture = try seed()
        try makeSampleClass(fixture.context)
        let child = UUID().uuidString
        let lesson = UUID().uuidString
        let notReadyKey = UpNextLedger.notReadyKey(child)

        UpNextLedger.synced.withRecords(in: fixture.context)
            .markNotReady(childID: child, lessonID: lesson, on: fixture.today)

        #expect(UpNextLedger.sampleClass.withRecords(in: fixture.context).notReady(for: child)[lesson] != nil)
        #expect(SyncedPreferencesStore.shared.get(key: notReadyKey) == nil)
        let suite = try #require(UserDefaults(suiteName: UpNextLedger.sampleClassSuiteName))
        #expect(suite.stringArray(forKey: notReadyKey)?.isEmpty == false)
    }

    @Test("In the Sample Class Up next adds today's pick on any device, into its own store and ledger")
    func sampleClassWritesItsOwnPicks() throws {
        clearSampleSuite()
        defer { clearSampleSuite() }
        let fixture = try seed()
        try makeSampleClass(fixture.context)
        let model = UpNextTodayModel()
        model.writesPicks = false
        model.useSampleClass()
        #expect(model.writesPicks)
        #expect(model.ledger.isSampleClass)
        let syncedBefore = UpNextLedger.synced.written(on: fixture.today)

        model.refresh(context: fixture.context, now: fixture.today)

        #expect(model.isActive)
        let card = try #require(model.cards.first)
        let planID = try #require(card.planObjectID)
        #expect(planID.persistentStore === fixture.context.persistentStoreCoordinator?.persistentStores.first)
        #expect(UpNextLedger.sampleClass.written(on: fixture.today)?.isEmpty == false)
        #expect(UpNextLedger.synced.written(on: fixture.today) == syncedBefore)
    }
}

extension UpNextTodayModelTests {

    @Test("A Sample Class with no strand picked plans nothing, and says which subjects have none")
    func sampleWithNoStrandSaysWhy() throws {
        clearSampleSuite()
        defer { clearSampleSuite() }
        let context = try CoreDataTestHelpers.makeContext()
        for number in 1...3 {
            let lesson = CoreDataTestHelpers.seedLesson(
                in: context, name: "Fractions \(number)", area: "Math", sequence: "Fractions"
            )
            lesson.orderInSequence = Int64(number)
        }
        for name in ["Ava", "Bea"] {
            _ = CoreDataTestHelpers.seedStudent(in: context, firstName: name, lastName: "Upper", level: .upper)
        }
        #expect(CoreDataTestHelpers.save(context))
        try makeSampleClass(context)
        let today = try CoreDataTestHelpers.day("2026-11-30")
        let model = UpNextTodayModel()
        model.useSampleClass()
        model.refresh(context: context, now: today)

        let list = UpNextRunningListBuilder.build(from: model, context: context, now: today)
        #expect(list.rows.isEmpty)
        #expect(model.waitingOnMac == nil)
        #expect(model.noStrandLines.contains { $0.hasPrefix("Math has no strand for 2 children") })
    }
}

/// Opening the Sample Class names its store's coordinator, which is how the
/// ledger knows it is there.
@Suite("Up next › Sample Class store")
@MainActor
struct UpNextSampleClassStoreTests {

    @Test("Switching to the Sample Class marks its context; My Class's stays unmarked")
    func switchMarksSampleContext() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("UpNextSampleClassStore-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let stack = try CoreDataTestHelpers.makeInMemoryStack()
        let store = ClassroomWorkspaceStore(
            primaryStack: stack,
            primaryDependencies: AppDependencies(coreDataStack: stack),
            hasOpenEditors: { false },
            sampleStoreURL: directory.appendingPathComponent("sample-classroom.sqlite")
        )

        await store.requestSwitch(to: .sampleClass, ask: { _ in })
        try #require(store.selection == .sampleClass)

        #expect(UpNextLedger.isSampleClass(store.activeDependencies.viewContext))
        #expect(!UpNextLedger.isSampleClass(store.primaryDependencies.viewContext))
    }
}
