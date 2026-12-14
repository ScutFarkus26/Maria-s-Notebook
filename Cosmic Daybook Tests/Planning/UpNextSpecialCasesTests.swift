import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The special cases in the planner (plan "Up next in three layers", step
/// 4): what each new kind does to a plan, the newer of two that clash wins,
/// Danny's plans are never touched, the Why line names the case, and the
/// running list keeps a lesson to its half or off its day.
@Suite("Up next: special cases")
struct UpNextSpecialCasesTests {

    private let calendar = AppCalendar.shared

    private func weekday(_ date: Date) -> Int { calendar.component(.weekday, from: date) }

    /// Ava (Math) had a lesson yesterday, Bea (Language) the day before:
    /// Bea has waited longest, so she leads.
    private func twoChildren() -> UpNextFixture {
        var fixture = UpNextFixture(children: ["Ava", "Bea"])
        fixture.strand("Math", "Fractions", count: 5)
        fixture.strand("Language", "Nouns", count: 5)
        fixture.current("Ava", .math, "Fractions")
        fixture.current("Bea", .language, "Nouns")
        fixture.give("Ava", "Fractions-1", on: -1)
        fixture.give("Bea", "Nouns-1", on: -2)
        return fixture
    }

    /// Ava alone with Math and Language: `older` is the strand that waited
    /// longer, so it is her lesson today.
    private func oneChild(older: String) -> UpNextFixture {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.strand("Math", "Fractions", count: 5)
        fixture.strand("Language", "Nouns", count: 5)
        fixture.current("Ava", .math, "Fractions")
        fixture.current("Ava", .language, "Nouns")
        fixture.give("Ava", "Fractions-1", on: older == "Fractions" ? -2 : -1)
        fixture.give("Ava", "Nouns-1", on: older == "Nouns" ? -2 : -1)
        return fixture
    }

    private func plan(_ fixture: UpNextFixture, with exceptions: [UpNextException]) -> UpNextResult {
        var input = fixture.input
        UpNextException.apply(exceptions, to: &input, calendar: calendar)
        return UpNextEngine.plan(input)
    }

    // MARK: Kept as before

    @Test("An entry saved before this build reads as before and writes back the same")
    func oldEntryReads() throws {
        let json = #"{"children":["Ava"],"fromNote":false,"id":"X1","kind":"unavailable","#
            + #""part":"afternoon","span":"everyWeek","weekday":4}"#
        let read = try #require(UpNextLedger.exception(from: json))
        #expect(read.kind == .unavailable)
        #expect(read.weekday == 4 && read.part == .afternoon && read.span == .everyWeek)
        #expect(read.addedAt == nil && read.keptOn == nil && read.endsWhen == nil)
        #expect(read.weekdays == nil && read.perWeek == nil && read.endedReason == nil)
        #expect(UpNextLedger.entry(read) == json)
        #expect(UpNextExceptionEnds.readsWhole(json, as: read))
    }

    @Test("With none in force (one ended yesterday) the planner plans as without them")
    func noneChangesNothing() {
        let fixture = twoChildren()
        let ended = UpNextException(
            kind: .moveUp, children: ["Ava"], endedOn: UpNextLedger.dayString(UpNextFixture.day(-1), calendar: calendar)
        )
        var input = fixture.input
        UpNextException.apply([ended], to: &input, calendar: calendar)
        #expect(input.specialCases.isEmpty)
        let plain = UpNextEngine.plan(fixture.input)
        let applied = UpNextEngine.plan(input)
        #expect(UpNextParityScenarios.describe(plain) == UpNextParityScenarios.describe(applied))
        #expect(plain.today.picks.map(\.why) == applied.today.picks.map(\.why))
        #expect(applied.today.picks.first?.children == ["Bea"])
        #expect(applied.today.picks.allSatisfy { $0.specialCaseID == nil })
    }

    // MARK: Move up, move down

    @Test("Move up: she goes first among the children due, and the Why line says so")
    func moveUpLeads() {
        let fixture = twoChildren()
        let standard = UpNextEngine.plan(fixture.input).today.picks
        #expect(standard.first?.children == ["Bea"])
        let up = UpNextException(kind: .moveUp, children: ["Ava"])
        let picks = plan(fixture, with: [up]).today.picks
        #expect(picks.first?.children == ["Ava"])
        #expect(picks.first?.specialCaseID == up.id)
        #expect(picks.first?.why?.contains("Ava goes first: move up") == true)
        #expect(picks.first?.why?.hasSuffix(".") == true)
        #expect(picks.dropFirst().allSatisfy { $0.specialCaseID == nil })
    }

    @Test("Move down: she goes last")
    func moveDownLast() {
        let down = UpNextException(kind: .moveDown, children: ["Bea"])
        let picks = plan(twoChildren(), with: [down]).today.picks
        #expect(picks.first?.children == ["Ava"])
        #expect(picks.first?.specialCaseID == down.id)
        #expect(picks.first?.why?.contains("Bea goes last: move down") == true)
        #expect(picks.contains { $0.children == ["Bea"] })
    }

    @Test("Move up in a subject she has no lesson in today changes nothing")
    func moveUpOtherSubject() {
        let up = UpNextException(kind: .moveUp, children: ["Ava"], subject: .geometry)
        let picks = plan(twoChildren(), with: [up]).today.picks
        #expect(picks.first?.children == ["Bea"])
        #expect(picks.allSatisfy { $0.specialCaseID == nil })
    }

    @Test("Move up in a subject: she has that subject first")
    func moveUpSubjectChoosesLesson() {
        let fixture = oneChild(older: "Nouns")
        #expect(UpNextEngine.plan(fixture.input).today.picks.first?.lessonID == "Nouns-2")
        let up = UpNextException(kind: .moveUp, children: ["Ava"], subject: .math)
        let first = plan(fixture, with: [up]).today.picks.first
        #expect(first?.lessonID == "Fractions-2")
        #expect(first?.specialCaseID == up.id)
        #expect(first?.why?.contains("Ava has Math first: move up in Math") == true)
    }

    @Test("Move down in a subject: she has that subject last")
    func moveDownSubjectLast() {
        let down = UpNextException(kind: .moveDown, children: ["Ava"], subject: .language)
        let first = plan(oneChild(older: "Nouns"), with: [down]).today.picks.first
        #expect(first?.lessonID == "Fractions-2")
        #expect(first?.specialCaseID == down.id)
        #expect(first?.why?.contains("Ava has Language last: move down in Language") == true)
    }

    // MARK: Only in, not on

    @Test("Only in: no lessons in the subject on other days; on its day the Why line names it")
    func onlyInDays() throws {
        let fixture = oneChild(older: "Fractions")
        #expect(UpNextEngine.plan(fixture.input).today.picks.first?.lessonID == "Fractions-2")
        let tomorrow = try #require(fixture.input.upcomingSchoolDays.first)
        let only = UpNextException(kind: .onlyIn, children: ["Ava"], subject: .math, weekdays: [weekday(tomorrow)])
        let result = plan(fixture, with: [only])
        #expect(!result.today.picks.contains { $0.subject == .math })
        #expect(result.today.picks.contains { $0.lessonID == "Nouns-2" })
        let math = try #require(result.preview.first?.picks.first { $0.subject == .math })
        #expect(math.specialCaseID == only.id)
        let day = UpNextException.weekdayName(weekday(tomorrow))
        #expect(math.why?.contains("Ava has Math only on \(day)s") == true)
        #expect(result.preview.dropFirst().allSatisfy { !$0.picks.contains { $0.subject == .math } })
    }

    @Test("Not on a day: no lessons in the subject that day; for a half, the planner still plans it")
    func notOnDay() {
        let fixture = oneChild(older: "Fractions")
        let today = fixture.input.today
        let allDay = UpNextException(kind: .notOn, children: ["Ava"], subject: .math, weekdays: [weekday(today)])
        let result = plan(fixture, with: [allDay])
        #expect(!result.today.picks.contains { $0.subject == .math })
        #expect(result.preview.first?.picks.contains { $0.subject == .math } == true)
        let afternoon = UpNextException(
            kind: .notOn, children: ["Ava"], part: .afternoon, subject: .math, weekdays: [weekday(today)]
        )
        #expect(plan(fixture, with: [afternoon]).today.picks.first?.lessonID == "Fractions-2")
    }

    @Test("Not on with no subject: she isn't available those days")
    func notOnNoSubject() {
        var fixture = twoChildren()
        let today = fixture.input.today
        let away = UpNextException(kind: .notOn, children: ["Ava"], weekdays: [weekday(today)])
        UpNextException.apply([away], to: &fixture.input, calendar: calendar)
        #expect(fixture.input.absent[today]?.contains("Ava") == true)
        #expect(fixture.input.specialCases[today]?["Ava"] == nil)
        #expect(!UpNextEngine.plan(fixture.input).today.picks.contains { $0.children.contains("Ava") })
    }

    // MARK: At most a number a week

    /// Ava's Math lessons on the line, by calendar week.
    private func mathByWeek(_ result: UpNextResult) -> [Date: Int] {
        var weeks: [Date: Int] = [:]
        for day in [result.today] + result.preview {
            let week = calendar.dateInterval(of: .weekOfYear, for: day.day)?.start ?? day.day
            weeks[week, default: 0] += day.picks.filter { $0.subject == .math && $0.children.contains("Ava") }.count
        }
        return weeks
    }

    private func mathOnly() -> UpNextFixture {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.strand("Math", "Fractions", count: 9)
        fixture.current("Ava", .math, "Fractions")
        fixture.give("Ava", "Fractions-1", on: -10)
        return fixture
    }

    @Test("At most once a week: what is picked counts, and no more comes that week")
    func atMostPerWeek() {
        let fixture = mathOnly()
        // Five days in a row: without the limit some week has two or more.
        #expect(mathByWeek(UpNextEngine.plan(fixture.input)).values.contains { $0 >= 2 })
        let limit = UpNextException(kind: .atMostPerWeek, children: ["Ava"], subject: .math, perWeek: 1)
        let limited = mathByWeek(plan(fixture, with: [limit]))
        #expect(limited.values.allSatisfy { $0 <= 1 })
        #expect(limited.values.reduce(0, +) >= 1)
    }

    @Test("At most once a week: a lesson given earlier this week counts")
    func atMostCountsGiven() throws {
        var fixture = mathOnly()
        let week = try #require(calendar.dateInterval(of: .weekOfYear, for: fixture.input.today))
        let earlier = try #require((1...6).first { week.contains(UpNextFixture.day(-$0)) })
        fixture.give("Ava", "Fractions-2", on: -earlier)
        #expect(UpNextEngine.plan(fixture.input).today.picks.contains { $0.subject == .math })
        let limit = UpNextException(kind: .atMostPerWeek, children: ["Ava"], subject: .math, perWeek: 1)
        #expect(!plan(fixture, with: [limit]).today.picks.contains { $0.subject == .math })
    }

    // MARK: Danny's plans

    /// The line's days, today first.
    private func lineDays(_ result: UpNextResult) -> [UpNextDay] { [result.today] + result.preview }

    /// Whether Up next itself (not Danny's plan) gave Ava Math that day.
    private func ownMath(_ day: UpNextDay) -> Bool {
        day.picks.contains { $0.subject == .math && $0.planID == nil && $0.children.contains("Ava") }
    }

    @Test("Danny's plan stays whatever a special case says, and counts toward a weekly limit before and after it")
    func teacherPlansUntouched() throws {
        var fixture = mathOnly()
        let line = [fixture.input.today] + fixture.input.upcomingSchoolDays
        func week(_ day: Date) -> Date? { calendar.dateInterval(of: .weekOfYear, for: day)?.start }
        // Danny plans Math on the first line day that shares its week with
        // the day before, so the week has line days before and after it.
        let planned = try #require(line.indices.dropFirst().first { week(line[$0]) == week(line[$0 - 1]) })
        let sameWeek = line.indices.filter { $0 != planned && week(line[$0]) == week(line[planned]) }
        fixture.input.plans = [UpNextPlan(id: "P1", lessonID: "Fractions-9", day: line[planned], children: ["Ava"])]
        let limit = UpNextException(kind: .atMostPerWeek, children: ["Ava"], subject: .math, perWeek: 1)
        // The plan alone takes no Math away from the day before it.
        #expect(ownMath(lineDays(UpNextEngine.plan(fixture.input))[planned - 1]))
        // Nor does the limit alone: that day is the first of its week.
        #expect(ownMath(lineDays(plan(mathOnly(), with: [limit]))[planned - 1]))

        let notOn = UpNextException(
            kind: .notOn, children: ["Ava"], subject: .math, weekdays: [weekday(line[planned])]
        )
        let down = UpNextException(kind: .moveDown, children: ["Ava"], subject: .math)
        var input = fixture.input
        UpNextException.apply([limit, notOn, down], to: &input, calendar: calendar)
        #expect(input.plans == fixture.input.plans)
        let days = lineDays(UpNextEngine.plan(input))
        let kept = days[planned].picks.filter { $0.planID == "P1" }
        #expect(kept.count == 1 && kept.first?.isTarget == true && kept.first?.children == ["Ava"])
        #expect(days[planned].picks.filter { $0.subject == .math }.count == 1)
        // Together: her one Math lesson that week is Danny's, so Up next
        // gives none on its other days, before the plan or after it.
        #expect(!sameWeek.isEmpty)
        for index in sameWeek {
            #expect(!ownMath(days[index]), "Math on line day \(index), in the planned lesson's week")
        }
    }

    // MARK: Clashes

    @Test("Two that clash: the newer wins; with no dates, the later saved")
    func clashNewerWins() {
        var fixture = twoChildren()
        let today = fixture.input.today
        let older = UpNextException(kind: .moveUp, children: ["Ava"], addedAt: UpNextFixture.day(-3))
        let newer = UpNextException(kind: .moveDown, children: ["Ava"], addedAt: UpNextFixture.day(-1))
        UpNextException.apply([newer, older], to: &fixture.input, calendar: calendar)
        #expect(fixture.input.specialCases[today]?["Ava"]?.moves.map(\.id) == [newer.id])

        var undated = twoChildren()
        let first = UpNextException(kind: .moveDown, children: ["Ava"])
        let second = UpNextException(kind: .moveUp, children: ["Ava"])
        UpNextException.apply([first, second], to: &undated.input, calendar: calendar)
        #expect(undated.input.specialCases[today]?["Ava"]?.moves.map(\.id) == [second.id])

        var pairs = twoChildren()
        let with = UpNextException(kind: .keepWith, children: ["Ava", "Bea"], addedAt: UpNextFixture.day(-3))
        let apart = UpNextException(kind: .keepApart, children: ["Ava", "Bea"], addedAt: UpNextFixture.day(-1))
        UpNextException.apply([apart, with], to: &pairs.input, calendar: calendar)
        #expect(pairs.input.pairs == [UpNextPair(.apart, "Ava", "Bea")])
    }
}

/// The running list (plan "Up next in three layers", step 4): only in and
/// not on keep a lesson to its half of the day or off the day, with the
/// case's words for the quiet note; Danny's plans are never limited.
@Suite("Up next: special cases in the running list")
struct UpNextSpecialCaseTimingTests {

    private let calendar = AppCalendar.shared

    private func weekday(_ date: Date) -> Int { calendar.component(.weekday, from: date) }

    private static let monday = Date(timeIntervalSince1970: 1_797_000_000)
    private static let tuesday = monday.addingTimeInterval(86_400)

    /// Two school days, 8:45 to 3:15, with no blocks.
    private static let days = [monday, tuesday].map {
        UpNextTimingDay(day: $0, start: 8 * 60 + 45, cleanUp: 15 * 60 + 15)
    }

    @Test("A lesson kept to the afternoon waits for it; one kept off the day goes to the next")
    func timingLimits() {
        let (monday, days) = (Self.monday, Self.days)
        var afternoon = UpNextTimingItem(id: "1", children: ["A"], length: 30)
        afternoon.limits[monday] = UpNextTimingLimit(half: .afternoon, words: "Ava has Math only in the afternoon")
        var off = UpNextTimingItem(id: "2", children: ["B"], length: 30)
        let words = "Bea has no Math lessons on Mondays"
        off.limits[monday] = UpNextTimingLimit(half: nil, words: words)
        let plain = UpNextTimingItem(id: "3", children: ["C"], length: 30)
        let result = UpNextTiming.schedule([afternoon, off, plain], days: days, nowMinute: nil)
        #expect(result.item("3")?.dayIndex == 0 && result.item("3")?.start == 8 * 60 + 45)
        #expect(result.item("1")?.dayIndex == 0)
        #expect((result.item("1")?.start ?? 0) >= ScheduleDayHalf.noon)
        #expect(result.item("2")?.dayIndex == 1)
        #expect(result.item("2")?.why == .specialCase(words))
        #expect(UpNextRunningWords.reason(.specialCase(words), names: [:]) == words)
    }

    @Test("The running list's limits come from only in and not on, never for Danny's plans")
    func timingLimitsFromCases() {
        let (monday, tuesday, days) = (Self.monday, Self.tuesday, Self.days)
        let only = UpNextException(
            kind: .onlyIn, children: ["Ava"], part: .morning, subject: .math, weekdays: [weekday(monday)]
        )
        let pick = UpNextPick(lessonID: "Fractions-2", subject: .math, children: ["Ava"])
        let limits = UpNextTimingDays.limits(
            for: pick, days: days, exceptions: [only], names: ["AVA": "Ava"], calendar: calendar
        )
        let words = "Ava has Math only on \(UpNextException.weekdayName(weekday(monday)))s in the morning"
        #expect(limits[monday] == UpNextTimingLimit(half: .morning, words: words))
        #expect(limits[tuesday] == UpNextTimingLimit(half: nil, words: words))
        var target = pick
        target.isTarget = true
        #expect(UpNextTimingDays.limits(
            for: target, days: days, exceptions: [only], names: [:], calendar: calendar
        ).isEmpty)
        let language = UpNextPick(lessonID: "Nouns-2", subject: .language, children: ["Ava"])
        #expect(UpNextTimingDays.limits(
            for: language, days: days, exceptions: [only], names: [:], calendar: calendar
        ).isEmpty)
    }
}
