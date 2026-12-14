import Foundation
import Testing
@testable import CosmicDaybook

/// The teacher's time with the other class as their lesson time (plan
/// "Merged classes add-on"): their lessons go only into it, sharing it
/// evenly; whatever doesn't fit waits for the next time with them and never
/// flows on into the day; the time is theirs, so no other lesson uses it.
@Suite("Up next adolescents' turn")
struct UpNextAdolescentTimingTests {
    private static let ava = "AVA"
    private static let sara = "SARA"
    private static let tiffy = "TIFFY"
    private static let baila = "BAILA"
    private static let others: Set<String> = [sara, tiffy, baila]

    private static func minute(_ hour: Int, _ minute: Int = 0) -> Int { hour * 60 + minute }

    private static let tuesday = Date(timeIntervalSince1970: 1_797_086_400)
    private static let thursday = tuesday.addingTimeInterval(2 * 86_400)

    /// 8:45 to 3:15, with the teacher's time with the adolescents 10:15–11:00.
    private static func day(_ date: Date = tuesday, kodesh: UpNextBusy? = nil) -> UpNextTimingDay {
        var day = UpNextTimingDay(day: date, start: minute(8, 45), cleanUp: minute(15, 15))
        day.lessonWindows = [UpNextBusy(
            start: minute(10, 15), end: minute(11), title: "With the adolescents", children: others
        )]
        day.otherClassChildren = others
        day.otherClassOnlyInWindows = true
        if let kodesh { day.childrenBusy = [kodesh] }
        return day
    }

    private static func item(_ id: String, _ children: Set<String>, length: Int = 20) -> UpNextTimingItem {
        UpNextTimingItem(id: id, children: children, length: length)
    }

    private func start(_ result: UpNextTiming.Result, _ id: String, day: Int = 0) -> Int? {
        result.item(id).flatMap { $0.dayIndex == day ? $0.start : nil }
    }

    @Test("Adolescent lessons go into the time first; the others fill the day around it")
    func intoTheTurn() {
        let list = [
            Self.item("upper 1", [Self.ava], length: 45), Self.item("upper 2", ["BEN"], length: 45),
            Self.item("upper 3", ["CAL"], length: 45),
            Self.item("sarahs", [Self.sara, Self.tiffy]), Self.item("baila", [Self.baila])
        ]
        let result = UpNextTiming.schedule(list, days: [Self.day()], nowMinute: nil)
        #expect(start(result, "sarahs") == Self.minute(10, 15))
        #expect(start(result, "baila") == Self.minute(10, 35))
        #expect(start(result, "upper 1") == Self.minute(8, 45))
        #expect(start(result, "upper 2") == Self.minute(9, 30))
        // The whole time is theirs: past it, not into what they left.
        #expect(start(result, "upper 3") == Self.minute(11))
    }

    @Test("A group with an upper child who joins sometimes goes into the time")
    func joinerGroupGoesIntoWindow() {
        let list = [Self.item("upper", ["BEN"], length: 100), Self.item("mixed", [Self.ava, Self.sara])]
        let result = UpNextTiming.schedule(list, days: [Self.day()], nowMinute: nil)
        #expect(start(result, "mixed") == Self.minute(10, 15))
        #expect(start(result, "upper") == Self.minute(11))
    }

    @Test("What doesn't fit in the time waits for the next time with them, never the open day")
    func overflowWaitsForNextTime() throws {
        // Three groups of different children fill it; Sara's second lesson
        // can't be in the same time as her first.
        let list = [
            Self.item("one", [Self.sara], length: 30), Self.item("two", [Self.tiffy], length: 30),
            Self.item("three", [Self.baila], length: 30), Self.item("four", [Self.sara], length: 30)
        ]
        let result = UpNextTiming.schedule(list, days: [Self.day(), Self.day(Self.thursday)], nowMinute: nil)
        // 45 minutes hold three groups of 15.
        #expect(start(result, "one") == Self.minute(10, 15))
        #expect(start(result, "two") == Self.minute(10, 30))
        #expect(start(result, "three") == Self.minute(10, 45))
        let four = try #require(result.item("four"))
        #expect(four.dayIndex == 1)
        #expect(four.start == Self.minute(10, 15))
        #expect(four.skipped[0] == .waitsForOtherClassTime("With the adolescents"))
    }

    @Test("The time is busy for upper lessons, even when theirs leave some of it")
    func windowIsBusyForUpperLessons() {
        let list = [
            Self.item("upper 1", [Self.ava], length: 90), Self.item("sara", [Self.sara]),
            Self.item("upper 2", ["BEN"], length: 20)
        ]
        let result = UpNextTiming.schedule(list, days: [Self.day()], nowMinute: nil)
        #expect(start(result, "sara") == Self.minute(10, 15))
        #expect(start(result, "upper 2") == Self.minute(11))
    }

    @Test("A gap before a group's return is never filled with one of theirs")
    func fillGapNeverMovesOtherClassItem() {
        let kodesh = UpNextBusy(start: Self.minute(8, 45), end: Self.minute(9, 30), title: "Kodesh", children: ["BEN"])
        let list = [
            Self.item("one", [Self.sara], length: 30), Self.item("two", [Self.tiffy], length: 30),
            Self.item("three", [Self.baila], length: 30), Self.item("ben", ["BEN"], length: 30),
            Self.item("four", [Self.sara], length: 15)
        ]
        let result = UpNextTiming.schedule(list, days: [Self.day(kodesh: kodesh)], nowMinute: nil)
        #expect(start(result, "ben") == Self.minute(9, 30))
        #expect(result.item("four")?.dayIndex != 0)
    }

    @Test("A lesson steps around its children's group inside the time")
    func kodeshInsideTheTurn() {
        let kodesh = UpNextBusy(
            start: Self.minute(10, 15), end: Self.minute(10, 30), title: "Kodesh", children: [Self.sara]
        )
        let list = [Self.item("sara", [Self.sara])]
        let result = UpNextTiming.schedule(list, days: [Self.day(kodesh: kodesh)], nowMinute: nil)
        #expect(start(result, "sara") == Self.minute(10, 30))
    }

    @Test("Today, the time starts no earlier than now")
    func turnAfterNow() {
        let list = [Self.item("sara", [Self.sara])]
        let result = UpNextTiming.schedule(list, days: [Self.day()], nowMinute: Self.minute(10, 30))
        #expect(start(result, "sara") == Self.minute(10, 30))
    }

    @Test("The day's end line falls below a lesson placed in the time")
    func endLineBelowTheTurn() {
        // Hour-long upper lessons fill the morning around the time; the third
        // doesn't fit before clean-up, but the adolescents' lesson after it
        // in the list is still today, so the line goes below it.
        var day = Self.day()
        day.cleanUp = Self.minute(11, 30)
        let list = [
            Self.item("upper 1", [Self.ava], length: 60), Self.item("upper 2", ["BEN"], length: 60),
            Self.item("upper 3", ["CAL"], length: 60), Self.item("sara", [Self.sara])
        ]
        let result = UpNextTiming.schedule(list, days: [day], nowMinute: nil)
        #expect(start(result, "sara") == Self.minute(10, 15))
        #expect(result.firstDayEndsBefore == 4)
    }

    @Test("Without the add-on, the older turn still places theirs first and lets the rest flow")
    func olderTurnStillWorks() {
        var day = Self.day()
        day.otherClassOnlyInWindows = false
        day.otherClassChildren = []
        let list = [
            Self.item("first", [Self.sara], length: 30), Self.item("second", [Self.baila], length: 30)
        ]
        let result = UpNextTiming.schedule(list, days: [day], nowMinute: nil)
        #expect(start(result, "first") == Self.minute(10, 15))
        #expect(start(result, "second") == Self.minute(8, 45))
    }
}
