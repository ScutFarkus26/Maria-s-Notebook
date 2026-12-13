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
        settings.strandLimitOn = true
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
        // Variety is off by standard: listed, but it doesn't count.
        #expect(!read.activeLeadOrder.contains(.variety))
        #expect(read.practiceStaleDays == UpNextSettings.standard.practiceStaleDays)
    }

    @Test("Longest without a lesson is always on")
    func longestAlwaysOn() {
        var settings = UpNextSettings.standard
        settings.leadRulesOff.insert(.longest)
        #expect(settings.isOn(.longest))
        #expect(!UpNextSettings.standard.isOn(.momentum))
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
