import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The Merged classes add-on (docs/Plans/Plan - Merged classes add-on.md):
/// the switch, the settings JSON, reading an older setup into it, writing
/// the old Up next keys for older builds, and the day's windows. Every store
/// here is in memory: never real iCloud key-value storage or the live notebook.
@Suite("Merged classes add-on")
@MainActor
struct MergedClassesAddOnTests {

    private static let tuesdayTurn = MergedClassesLegacy.Turn(weekday: "Tuesday", start: 615, length: 45)
    private static let thursdayTurn = MergedClassesLegacy.Turn(weekday: "Thursday", start: 615, length: 45)

    private static func day(_ number: Int) throws -> Date {
        try #require(AppCalendar.shared.date(from: DateComponents(year: 2026, month: 12, day: number)))
    }

    private static func signals(_ levels: Set<String>, turns: [MergedClassesLegacy.Turn] = [])
        -> MergedClassesAddOn.Signals {
        MergedClassesAddOn.Signals(levels: levels, turns: turns)
    }

    // MARK: - The switch

    @Test("An unset switch follows the notebook: on only with the other class and a time set up")
    func unsetFollowsNotebook() {
        let both = MergedClassesAddOn.resolve(
            store: .memory(), signals: Self.signals(["Upper", "Adolescent"], turns: [Self.tuesdayTurn])
        )
        #expect(both.isOn)
        let childrenOnly = MergedClassesAddOn.resolve(store: .memory(), signals: Self.signals(["Upper", "Adolescent"]))
        #expect(!childrenOnly.isOn)
        let turnOnly = MergedClassesAddOn.resolve(
            store: .memory(), signals: Self.signals(["Upper"], turns: [Self.tuesdayTurn])
        )
        #expect(!turnOnly.isOn)
        let fresh = MergedClassesAddOn.resolve(store: .memory(), signals: Self.signals([]))
        #expect(!fresh.isOn)

        // Saved Up next days count as a setup too.
        let store = UpNextSettingsStore.Backing.memory()
        store.set(#"{"adolescentDays":["Tuesday"]}"#, UpNextSettingsStore.rulesKey)
        #expect(MergedClassesAddOn.resolve(store: store, signals: Self.signals(["Adolescent"])).isOn)
    }

    @Test("A notebook with only the starter lanes and adolescents starts off")
    func starterLanesOnlyIsOff() throws {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        TimetableService.makeStarterLanes(in: context)
        CoreDataTestHelpers.seedStudent(in: context, firstName: "Sara", lastName: "Z", level: .adolescent)
        #expect(CoreDataTestHelpers.save(context))
        let resolved = MergedClassesAddOn.resolved(in: context, store: .memory(), today: try Self.day(14))
        #expect(!resolved.isOn)
        #expect(resolved.settings.times.isEmpty)
    }

    @Test("The guide's turn in the adolescent room turns an unset switch on and gives the times")
    func turnInTheRoomReadsAsOn() throws {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        TimetableService.makeStarterLanes(in: context)
        let sara = CoreDataTestHelpers.seedStudent(in: context, firstName: "Sara", lastName: "Z", level: .adolescent)
        UpNextClassDay.addAdolescentTurn(
            adolescentIDs: [try #require(sara.id?.uuidString)], in: context, settings: .standard
        )
        #expect(CoreDataTestHelpers.save(context))
        let resolved = MergedClassesAddOn.resolved(in: context, store: .memory(), today: try Self.day(14))
        #expect(resolved.isOn)
        #expect(resolved.settings.times.map(\.weekday) == ["Tuesday", "Thursday"])
        #expect(resolved.settings.times.allSatisfy { $0.start == 615 && $0.length == 45 })
    }

    @Test("A stored switch wins over the notebook either way")
    func storedSwitchWins() {
        let store = UpNextSettingsStore.Backing.memory()
        MergedClassesAddOn.setEnabled(false, in: store)
        let withSetup = Self.signals(["Adolescent"], turns: [Self.tuesdayTurn])
        #expect(!MergedClassesAddOn.resolve(store: store, signals: withSetup).isOn)
        MergedClassesAddOn.setEnabled(true, in: store)
        #expect(MergedClassesAddOn.resolve(store: store, signals: Self.signals([])).isOn)
    }

    @Test("The add-on's keys sync across devices")
    func keysAreSynced() {
        #expect(SyncedPreferencesStore.syncedKeyPrefixes.contains(MergedClassesFlags.keyPrefix))
        #expect(MergedClassesFlags.enabledKey.hasPrefix(MergedClassesFlags.keyPrefix))
        #expect(MergedClassesFlags.settingsKey.hasPrefix(MergedClassesFlags.keyPrefix))
    }

    // MARK: - Settings

    @Test("The settings round-trip, and missing or unknown fields read their defaults")
    func settingsJSONRoundTripsAndToleratesMissingFields() throws {
        var settings = MergedClassesSettings.standard
        settings.times = [.init(weekday: "Tuesday", start: 615, length: 45)]
        settings.subjects = [.math]
        settings.groupSize = 4
        settings.joinsSometimes = ["ABC"]
        let text = try #require(settings.encoded())
        #expect(MergedClassesSettings.decode(text) == settings)

        let sparse = try #require(MergedClassesSettings.decode(#"{"groupSize":99,"otherLevel":"Upper","subjects":[]}"#))
        #expect(sparse.groupSize == 6)
        #expect(sparse.level == .adolescent, "the other class is never the upper children")
        #expect(sparse.subjects == UpNextSubject.adolescentSubjects)
        #expect(sparse.times.isEmpty)
        let oddDay = try #require(MergedClassesSettings.decode(
            #"{"times":[{"weekday":"Someday","start":600,"length":30},{"weekday":"Monday","start":0,"length":999}]}"#
        ))
        #expect(oddDay.times.map(\.weekday) == ["Monday"])
        #expect(oddDay.times.first?.start == 6 * 60)
        #expect(oddDay.times.first?.length == 180)
    }

    @Test("Children split into groups of about the group size")
    func groupsOfAboutThree() {
        let settings = MergedClassesSettings.standard
        #expect(settings.groups(Array(1...7)).map(\.count) == [4, 3])
        #expect(settings.groups(Array(1...6)).map(\.count) == [3, 3])
        #expect(settings.groups(Array(1...5)).map(\.count) == [3, 2])
        #expect(settings.groups(Array(1...4)).map(\.count) == [4])
        #expect(settings.groups(Array(1...2)).map(\.count) == [2])
        #expect(settings.groups(Array(1...9), limit: 2).map(\.count) == [5, 4])
        #expect(settings.groups([Int]()).isEmpty)
        #expect(MergedClassesSettings.capacity(minutes: 45) == 3)
        #expect(MergedClassesSettings.capacity(minutes: 10) == 1)
    }

    // MARK: - Reading an older setup

    @Test("The guide's turns become the times, once each")
    func migratesFromTurns() {
        let settings = MergedClassesLegacy.settings(
            rules: .none, turns: [Self.thursdayTurn, Self.tuesdayTurn, Self.tuesdayTurn]
        )
        #expect(settings.times.map(\.weekday) == ["Tuesday", "Thursday"])
        #expect(settings.times.allSatisfy { $0.start == 615 && $0.length == 45 })
        #expect(settings.subjects == [.math, .geometry])
        #expect(settings.groupSize == 3)
        #expect(settings.level == .adolescent)
        #expect(settings.joinsSometimes.isEmpty)
        // The same ids on every read, so unsaved rows keep their place.
        let again = MergedClassesLegacy.settings(rules: .none, turns: [Self.tuesdayTurn, Self.thursdayTurn])
        #expect(again.times.map(\.id) == settings.times.map(\.id))
    }

    @Test("Up next's saved days, start, length and subjects become the settings without a turn")
    func migratesFromUpNextRulesKeys() {
        let rules = MergedClassesLegacy.SavedRules(
            json: #"{"adolescentDays":["Thursday","Monday"],"adolescentStart":600,"adolescentLength":30,"#
                + #""adolescentSubjects":["math"]}"#
        )
        let settings = MergedClassesLegacy.settings(rules: rules, turns: [])
        #expect(settings.times.map(\.weekday) == ["Monday", "Thursday"])
        #expect(settings.times.allSatisfy { $0.start == 600 && $0.length == 30 })
        #expect(settings.subjects == [.math])
        // Turns win over saved days: they are what plans today.
        let both = MergedClassesLegacy.settings(rules: rules, turns: [Self.tuesdayTurn])
        #expect(both.times.map(\.weekday) == ["Tuesday"])
        #expect(both.subjects == [.math])
    }

    @Test("No older setup, no times")
    func noLegacyGivesEmptyTimes() {
        #expect(MergedClassesLegacy.settings(rules: .none, turns: []).times.isEmpty)
        #expect(MergedClassesLegacy.settings(rules: .init(json: #"{"adolescentDays":[]}"#), turns: []).times.isEmpty)
        #expect(!MergedClassesLegacy.hasSetup(rules: .init(json: #"{"adolescentDays":[]}"#), turns: []))
        #expect(!MergedClassesLegacy.hasSetup(rules: .init(json: "not json"), turns: []))
    }

    @Test("A new notebook's Up next has no adolescent days")
    func newStandardHasNoAdolescentDays() {
        #expect(UpNextSettings.standard.adolescentDays.isEmpty)
        #expect(UpNextSettingsStore.standing(in: .memory()).adolescentDays.isEmpty)
    }

    // MARK: - Older builds

    @Test("Saving the add-on writes its time where older builds read it")
    func saveWritesOldKeysForOlderBuilds() {
        let store = UpNextSettingsStore.Backing.memory()
        var settings = MergedClassesSettings.standard
        settings.times = [
            .init(weekday: "Thursday", start: 615, length: 45), .init(weekday: "Tuesday", start: 600, length: 40)
        ]
        settings.subjects = [.math]
        MergedClassesAddOn.save(settings, in: store)
        let standing = UpNextSettingsStore.standing(in: store)
        #expect(standing.adolescentDays == ["Tuesday", "Thursday"])
        #expect(standing.adolescentStart == 600)
        #expect(standing.adolescentLength == 40)
        #expect(standing.adolescentSubjects == [.math])
        let saved = (store.get(MergedClassesFlags.settingsKey) as? String).flatMap(MergedClassesSettings.decode)
        #expect(saved == settings)
    }

    @Test("A How it plans save keeps the add-on's days for older builds")
    func howItPlansSaveKeepsMirroredDays() {
        let store = UpNextSettingsStore.Backing.memory()
        var settings = MergedClassesSettings.standard
        settings.times = [
            .init(weekday: "Tuesday", start: 615, length: 45), .init(weekday: "Thursday", start: 615, length: 45)
        ]
        MergedClassesAddOn.save(settings, in: store)
        UpNextSettingsStore.saveStanding(.standard, in: store)
        #expect(UpNextSettingsStore.standing(in: store).adolescentDays == ["Tuesday", "Thursday"])
        #expect(UpNextSettingsStore.standing(in: store).adolescentStart == 615)
    }

    @Test("Without saved add-on settings, a How it plans save leaves the old keys as they were")
    func noAddOnSaveLeavesOldKeys() {
        let store = UpNextSettingsStore.Backing.memory()
        var old = UpNextSettings.standard
        old.adolescentDays = ["Monday"]
        UpNextSettingsStore.saveStanding(old, in: store)
        #expect(UpNextSettingsStore.standing(in: store).adolescentDays == ["Monday"])
    }

    // MARK: - Windows

    @Test("The add-on's times are the windows; turns don't add to them")
    func windowsPreferTimesOverTurns() throws {
        var settings = MergedClassesSettings.standard
        settings.times = [.init(weekday: "Tuesday", start: 615, length: 45)]
        let turn = AwayTurn(
            blockID: UUID(), roomName: "Adolescent room", holdsAdolescentLessons: true, startMinute: 540, endMinute: 600
        )
        let tuesday = try Self.day(15)
        let windows = MergedClassesWindows.windows(
            on: tuesday, settings: settings, turns: [turn], calendar: AppCalendar.shared
        )
        #expect(windows.map(\.start) == [615])
        #expect(windows.first?.end == 660)
        #expect(windows.first?.title == "With the adolescents")
        #expect(windows.first?.rangeText == "10:15–11:00")
        #expect(windows.first?.capacity == 3)
        #expect(MergedClassesWindows.windows(
            on: try Self.day(16), settings: settings, turns: [turn], calendar: AppCalendar.shared
        ).isEmpty)
    }

    @Test("Without times of its own, the windows are the guide's turns in the adolescent room")
    func windowsFallBackToTurns() throws {
        let inRoom = AwayTurn(
            blockID: UUID(), roomName: "Adolescent room", holdsAdolescentLessons: true, startMinute: 615, endMinute: 660
        )
        let elsewhere = AwayTurn(
            blockID: UUID(), roomName: "Art room", holdsAdolescentLessons: false, startMinute: 540, endMinute: 600
        )
        let windows = MergedClassesWindows.windows(
            on: try Self.day(15), settings: .standard, turns: [inRoom, elsewhere], calendar: AppCalendar.shared
        )
        #expect(windows.map(\.start) == [615])
        #expect(windows.first?.fromTurn == true)
    }

    @Test("Joiners live in the settings JSON, not in the notebook's model")
    func noSchemaChange() throws {
        var settings = MergedClassesSettings.standard
        settings.joinsSometimes = ["8C2B0E36-1111-2222-3333-444455556666"]
        let text = try #require(settings.encoded())
        #expect(text.contains("joinsSometimes"))
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        let model = context.persistentStoreCoordinator?.managedObjectModel
        let attributes = (model?.entities ?? []).flatMap { $0.attributesByName.keys }
        #expect(!attributes.contains { $0.localizedCaseInsensitiveContains("joins") })
        #expect(!attributes.contains { $0.localizedCaseInsensitiveContains("mergedClass") })
    }
}
