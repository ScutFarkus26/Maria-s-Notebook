import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Where How it plans keeps its settings (plan "Up next rules in Settings",
/// review fixes): the Sample Class never changes My Class's settings, and
/// putting a change into use (or undoing it) never puts back a subject's mode.
@Suite("Up next: How it plans settings store")
@MainActor
struct UpNextRulesStoreTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        return calendar
    }

    private func today() throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
    }

    @Test("Applying in the Sample Class leaves My Class's synced settings as they were")
    func sampleClassLeavesSyncedStore() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let coordinator = try #require(context.persistentStoreCoordinator)
        coordinator.name = CoreDataStack.sampleClassroomCoordinatorName
        let synced = SyncedPreferencesStore.shared
        let keys = [UpNextSettingsStore.rulesKey, UpNextSettingsStore.scheduleKey, UpNextSettingsStore.largestGroupKey]
        let before = keys.map { synced.get(key: $0).map { String(describing: $0) } }

        let model = UpNextRulesModel()
        model.calendar = calendar
        model.draft.largestGroup = 2
        model.draft.practiceFirst = !model.draft.practiceFirst
        model.apply(.today, context: context, ledger: UpNextLedger.sampleClass, now: try today())
        model.apply(.goingForward, context: context, ledger: .synced, now: try today())

        let after = keys.map { synced.get(key: $0).map { String(describing: $0) } }
        #expect(after == before)
        #expect(model.undo == nil)
        #expect(model.appliedLine == nil)
    }

    @Test("Applying How it plans never puts back a mode Subjects changed since the page opened")
    func applyKeepsModes() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let store = UpNextSettingsStore.Backing.memory()
        let model = UpNextRulesModel()
        model.calendar = calendar
        model.store = store
        model.load(context: context, now: try today())

        // Subjects changes a mode while How it plans is open.
        store.set(UpNextMode.whenReady.rawValue, UpNextSettingsStore.modeKey(.math))
        model.draft.largestGroup = 2
        model.apply(.today, context: context, ledger: .inMemory(), now: try today())

        let standing = UpNextSettingsStore.standing(in: store)
        #expect(standing.largestGroup == 2)
        #expect(standing.mode(.math) == .whenReady)
        #expect(!model.hasChanges)

        // Subjects changes it again; Undo puts back the size, not the mode.
        store.set(UpNextMode.inOrder.rawValue, UpNextSettingsStore.modeKey(.math))
        model.undoLast(context: context, ledger: .inMemory(), now: try today())
        let undone = UpNextSettingsStore.standing(in: store)
        #expect(undone.largestGroup == UpNextSettings.standard.largestGroup)
        #expect(undone.mode(.math) == .inOrder)
    }

    @Test("A change kept for one day or for later plans with today's modes")
    func scheduledChangeKeepsModes() throws {
        let today = try today()
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: today))
        var draft = UpNextSettings.standard
        draft.largestGroup = 3
        draft.modes[.math] = .whenReady
        var standing = UpNextSettings.standard
        standing.modes[.math] = .inOrder
        let (kept, schedule) = UpNextRulesSchedule.none.applying(
            draft, start: .tomorrowOnly(tomorrow), standing: standing, today: today, calendar: calendar
        )
        let resolved = schedule.resolve(standing: kept, on: tomorrow, calendar: calendar)
        #expect(resolved.largestGroup == 3)
        #expect(resolved.mode(.math) == .inOrder)
    }
}
