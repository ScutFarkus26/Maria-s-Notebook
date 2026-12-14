import Foundation
import Testing
@testable import CosmicDaybook

/// How Up next plans a day (plan "Up next rules in Settings"): the settings
/// save and read back, the start choices, a changed setting changes the
/// plan, Try it and the Why line.
@Suite("Up next: How it plans settings")
struct UpNextRulesSettingsTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        return calendar
    }

    @Test("Every setting saves and reads back")
    func roundTrip() throws {
        var settings = UpNextSettings.standard
        settings.leadOrder = [.variety, .longest, .momentum]
        settings.leadRulesOff = [.missesAhead]
        settings.untouchedSchoolDays = 8
        settings.childLimitOn = false
        settings.strandLimitWeeks = 3
        settings.practiceFirst = false
        settings.usePrerequisites = false
        settings.bestGroupFrom = 2
        settings.bigGroupShare = 75
        settings.onePerHalf = false
        settings.warnTwoInHalf = false
        settings.groupWaitsDays = 4
        settings.adolescentSubjects = [.math]
        settings.adolescentStart = 9 * 60
        settings.adolescentDays = ["Monday"]
        settings.checkInWeeks = 8
        let data = try JSONEncoder().encode(settings)
        let read = try JSONDecoder().decode(UpNextSettings.self, from: data)
        #expect(read == settings)
    }

    @Test("Unknown rules and a missing field read as standard")
    func forgivingRead() throws {
        let json = #"{"largestGroup":4,"leadOrder":["somethingNew","variety"],"bigGroupShare":50}"#
        let read = try JSONDecoder().decode(UpNextSettings.self, from: Data(json.utf8))
        #expect(read.largestGroup == 4)
        #expect(read.leadOrder == [.variety])
        #expect(read.fullLeadOrder.first == .variety)
        #expect(Set(read.fullLeadOrder) == Set(UpNextLeadRule.standardOrder))
        // Variety is built in (plan "Up next in three layers"): it always
        // counts. Lessons she'll miss is off by standard: listed, not counted.
        #expect(read.activeLeadOrder.contains(.variety))
        #expect(!read.activeLeadOrder.contains(.missesAhead))
        #expect(read.practiceStaleDays == UpNextSettings.standard.practiceStaleDays)
    }

    @Test("Longest, momentum and variety are always on; lessons she'll miss is off by standard")
    func builtInsAlwaysOn() {
        var settings = UpNextSettings.standard
        settings.leadRulesOff.formUnion([.longest, .momentum, .variety])
        #expect(settings.isOn(.longest))
        #expect(settings.isOn(.momentum))
        #expect(settings.isOn(.variety))
        #expect(UpNextSettings.standard.isOn(.momentum))
        #expect(!UpNextSettings.standard.isOn(.missesAhead))
    }

    @Test("Saved for older builds: the wait limit on, and a built-in never saved as off")
    func savedForOlderBuilds() throws {
        var settings = UpNextSettings.standard
        settings.leadRulesOff = [.missesAhead, .momentum, .variety]
        let data = try JSONEncoder().encode(settings)
        let saved = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(saved["strandLimitOn"] as? Bool == true)
        #expect(saved["leadRulesOff"] as? [String] == ["missesAhead"])
        // A saved switch that turned a built-in off reads as on.
        let old = #"{"leadRulesOff":["momentum","variety"],"strandLimitOn":false}"#
        let read = try JSONDecoder().decode(UpNextSettings.self, from: Data(old.utf8))
        #expect(read.isOn(.momentum) && read.isOn(.variety))
        #expect(read.leadRulesOff.isEmpty)
    }

    // MARK: When it starts

    @Test("Tomorrow only: that day plans with the change, the next goes back")
    func tomorrowOnly() throws {
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: today))
        let after = try #require(calendar.date(byAdding: .day, value: 2, to: today))
        let standard = UpNextSettings.standard
        var changed = standard
        changed.largestGroup = 3
        let (standing, schedule) = UpNextRulesSchedule.none.applying(
            changed, start: .tomorrowOnly(tomorrow), standing: .standard, today: today, calendar: calendar
        )
        #expect(standing == .standard)
        #expect(schedule.resolve(standing: standing, on: today, calendar: calendar) == standard)
        #expect(schedule.resolve(standing: standing, on: tomorrow, calendar: calendar).largestGroup == 3)
        #expect(schedule.resolve(standing: standing, on: after, calendar: calendar) == standard)
    }

    @Test("Going forward: today keeps what it had, the next school day on changes")
    func goingForward() throws {
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: today))
        let standard = UpNextSettings.standard
        var changed = standard
        changed.largestGroup = 6
        let (standing, schedule) = UpNextRulesSchedule.none.applying(
            changed, start: .goingForward(tomorrow), standing: .standard, today: today, calendar: calendar
        )
        #expect(standing == changed)
        #expect(schedule.resolve(standing: standing, on: today, calendar: calendar) == standard)
        #expect(schedule.resolve(standing: standing, on: tomorrow, calendar: calendar).largestGroup == 6)
    }

    @Test("Today: the change is in use at once, with nothing left waiting")
    func startsToday() throws {
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
        var changed = UpNextSettings.standard
        changed.largestGroup = 2
        let (standing, schedule) = UpNextRulesSchedule.none.applying(
            changed, start: .today, standing: .standard, today: today, calendar: calendar
        )
        #expect(standing == changed)
        #expect(schedule == .none)
    }

    // MARK: A changed setting changes the plan

    private func pairFixture() -> UpNextFixture {
        var fixture = UpNextFixture(children: ["Ava", "Bea"])
        fixture.strand("Math", "Fractions", count: 3)
        fixture.current("Ava", .math, "Fractions")
        fixture.current("Bea", .math, "Fractions")
        return fixture
    }

    @Test("Largest group 1 gives each child her own lesson")
    func largestGroupChanges() {
        var fixture = pairFixture()
        let standard = UpNextEngine.plan(fixture.input)
        fixture.settings.largestGroup = 1
        let changed = UpNextEngine.plan(fixture.input)
        #expect(standard.today.picks.contains { $0.children.count == 2 })
        #expect(changed.today.picks.allSatisfy { $0.children.count == 1 })
    }

    @Test("The adolescents' subjects follow step 7")
    func adolescentSubjects() {
        var settings = UpNextSettings.standard
        #expect(UpNextClassDay.adolescentTurnTitle(settings.adolescentSubjects) == UpNextClassDay.adolescentTurnTitle)
        settings.adolescentSubjects = [.math, .language]
        #expect(UpNextClassDay.adolescentTurnTitle(settings.adolescentSubjects) == "Adolescent math & language")
    }

    // MARK: Try it and Why

    @Test("Try it counts lessons and children missing out, and says what moves")
    func tryIt() {
        var fixture = pairFixture()
        let before = UpNextEngine.plan(fixture.input).today
        fixture.settings.largestGroup = 1
        let after = UpNextEngine.plan(fixture.input).today
        let roster = UpNextTryIt.Roster(children: ["Ava", "Bea"], names: ["Ava": "Ava", "Bea": "Bea"])
        let result = UpNextTryIt.compare(before: before, after: after, roster: roster)
        #expect(result.lessonsBefore == 1)
        #expect(result.lessonsAfter == 2)
        #expect(result.missingBefore == 0)
        #expect(!result.moves.isEmpty)
    }

    @Test("Changed settings are listed in plain words")
    func changeLines() {
        var changed = UpNextSettings.standard
        changed.largestGroup = 6
        changed.practiceFirst = false
        let lines = changed.changes(from: .standard)
        #expect(lines.count == 2)
        #expect(UpNextSettings.standard.changes(from: .standard).isEmpty)
    }

    @Test("Each lesson the planner picks says why, naming who led")
    func whyLine() throws {
        let fixture = pairFixture()
        let pick = try #require(UpNextEngine.plan(fixture.input).today.picks.first)
        let why = try #require(pick.why)
        #expect(why.contains("Ava") || why.contains("Bea"))
        #expect(why.contains("Fractions"))
        #expect(why.hasSuffix("."))
    }

    @Test("Prerequisites off: a lesson waiting on another can be given")
    func prerequisitesOff() {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.strand("Math", "Fractions", count: 3)
        fixture.current("Ava", .math, "Fractions")
        fixture.input.prerequisites["Fractions-1"] = ["Decimals-1"]
        #expect(!UpNextEngine.plan(fixture.input).today.picks.contains { $0.lessonID == "Fractions-1" })
        fixture.settings.usePrerequisites = false
        #expect(UpNextEngine.plan(fixture.input).today.picks.contains { $0.lessonID == "Fractions-1" })
    }

}

/// Settings saved before the built-ins are saved again once for older
/// builds, and "Still need these?" keeps its own key (plan "Up next in three
/// layers", review fixes).
@Suite("Up next: settings saved again for older builds")
@MainActor
struct UpNextSettingsOlderBuildsTests {

    private func json(_ text: Any?) throws -> [String: Any] {
        let string = try #require(text as? String)
        return try #require(try JSONSerialization.jsonObject(with: Data(string.utf8)) as? [String: Any])
    }

    @Test("What an older build reads as off is saved as on, the rest as it was, and only once")
    func savedAgain() throws {
        let store = UpNextSettingsStore.Backing.memory()
        let old = #"{"largestGroup":4,"leadRulesOff":["missesAhead","momentum"],"somethingNew":7,"#
            + #""strandLimitOn":false}"#
        store.set(old, UpNextSettingsStore.rulesKey)
        let missing = #"{"before":{"largestGroup":5},"oneDay":"2026-12-15","until":"2026-12-20"}"#
        store.set(missing, UpNextSettingsStore.scheduleKey)

        #expect(UpNextSettingsStore.saveAgainForOlderBuilds(in: store))
        let rules = try json(store.get(UpNextSettingsStore.rulesKey))
        #expect(rules["strandLimitOn"] as? Bool == true)
        #expect(rules["leadRulesOff"] as? [String] == ["missesAhead"])
        #expect(rules["largestGroup"] as? Int == 4)
        #expect(rules["somethingNew"] as? Int == 7)
        let schedule = try json(store.get(UpNextSettingsStore.scheduleKey))
        let before = try #require(schedule["before"] as? [String: Any])
        #expect(before["strandLimitOn"] as? Bool == true)
        #expect(before["leadRulesOff"] as? [String] == ["missesAhead"])
        #expect(before["largestGroup"] as? Int == 5)
        #expect(schedule["until"] as? String == "2026-12-20")
        #expect(schedule["oneDaySettings"] == nil)

        // A second run finds nothing to do and writes nothing.
        let (rulesText, scheduleText) = (
            store.get(UpNextSettingsStore.rulesKey) as? String, store.get(UpNextSettingsStore.scheduleKey) as? String
        )
        #expect(!UpNextSettingsStore.saveAgainForOlderBuilds(in: store))
        #expect(store.get(UpNextSettingsStore.rulesKey) as? String == rulesText)
        #expect(store.get(UpNextSettingsStore.scheduleKey) as? String == scheduleText)
    }

    @Test("Nothing saved, nothing written; settings this build saved are already right")
    func nothingToSave() throws {
        let empty = UpNextSettingsStore.Backing.memory()
        #expect(!UpNextSettingsStore.saveAgainForOlderBuilds(in: empty))
        #expect(empty.get(UpNextSettingsStore.rulesKey) == nil)
        #expect(empty.get(UpNextSettingsStore.scheduleKey) == nil)
        #expect(empty.get(UpNextSettingsStore.checkInWeeksKey) == nil)

        let store = UpNextSettingsStore.Backing.memory()
        var settings = UpNextSettings.standard
        settings.largestGroup = 4
        UpNextSettingsStore.saveStanding(settings, in: store)
        let text = store.get(UpNextSettingsStore.rulesKey) as? String
        #expect(!UpNextSettingsStore.saveAgainForOlderBuilds(in: store))
        #expect(store.get(UpNextSettingsStore.rulesKey) as? String == text)
    }

    @Test("Still need these? keeps its own key: an older build's save can't put it back to 6")
    func checkInOwnKey() throws {
        let store = UpNextSettingsStore.Backing.memory()
        var settings = UpNextSettings.standard
        settings.checkInWeeks = 3
        UpNextSettingsStore.saveStanding(settings, in: store)
        #expect(store.get(UpNextSettingsStore.checkInWeeksKey) as? Int == 3)

        // An older build saves the rules again without the field.
        store.set(#"{"largestGroup":4,"strandLimitOn":true,"leadRulesOff":[]}"#, UpNextSettingsStore.rulesKey)
        #expect(UpNextSettingsStore.standing(in: store).checkInWeeks == 3)
        let day = try CoreDataTestHelpers.day("2026-12-15")
        var oneDay = UpNextSettings.standard
        oneDay.checkInWeeks = 9
        UpNextSettingsStore.setSchedule(
            UpNextRulesSchedule(oneDay: "2026-12-15", oneDaySettings: oneDay), in: store
        )
        #expect(UpNextSettingsStore.settings(for: day, calendar: AppCalendar.shared, in: store).checkInWeeks == 3)
    }

    @Test("A value saved only in the rules moves to its own key the first time")
    func checkInMoves() throws {
        let store = UpNextSettingsStore.Backing.memory()
        let saved = #"{"checkInWeeks":4,"leadRulesOff":["missesAhead"],"strandLimitOn":true}"#
        store.set(saved, UpNextSettingsStore.rulesKey)
        #expect(UpNextSettingsStore.standing(in: store).checkInWeeks == 4)
        #expect(UpNextSettingsStore.saveAgainForOlderBuilds(in: store))
        #expect(store.get(UpNextSettingsStore.checkInWeeksKey) as? Int == 4)
        #expect(!UpNextSettingsStore.saveAgainForOlderBuilds(in: store))

        // The standard value needs no key of its own.
        let standard = UpNextSettingsStore.Backing.memory()
        standard.set(#"{"checkInWeeks":6,"leadRulesOff":[],"strandLimitOn":true}"#, UpNextSettingsStore.rulesKey)
        #expect(!UpNextSettingsStore.saveAgainForOlderBuilds(in: standard))
        #expect(standard.get(UpNextSettingsStore.checkInWeeksKey) == nil)
    }
}
