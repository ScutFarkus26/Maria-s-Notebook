import Foundation
import Testing
@testable import CosmicDaybook

/// The adolescents' turn as their lesson time (plan "Adolescents in Up
/// next"): their lessons go into it first, whatever their place in the
/// list; whatever doesn't fit flows on like any lesson; the time they leave
/// is free for the others.
@Suite("Up next adolescents' turn")
struct UpNextAdolescentTimingTests {
    private static let ava = "AVA"
    private static let sara = "SARA"
    private static let tiffy = "TIFFY"
    private static let baila = "BAILA"

    private static func minute(_ hour: Int, _ minute: Int = 0) -> Int { hour * 60 + minute }

    private static let tuesday = Date(timeIntervalSince1970: 1_797_086_400)

    /// 8:45 to 3:15, with the adolescents' turn 10:15–11:00.
    private static func day(kodesh: UpNextBusy? = nil) -> UpNextTimingDay {
        var day = UpNextTimingDay(day: tuesday, start: minute(8, 45), cleanUp: minute(15, 15))
        day.lessonWindows = [UpNextBusy(
            start: minute(10, 15), end: minute(11), title: "Adolescent room", children: [sara, tiffy, baila]
        )]
        if let kodesh { day.childrenBusy = [kodesh] }
        return day
    }

    private static func item(_ id: String, _ children: Set<String>, length: Int = 20) -> UpNextTimingItem {
        UpNextTimingItem(id: id, children: children, length: length)
    }

    private func start(_ result: UpNextTiming.Result, _ id: String) -> Int? {
        result.item(id).flatMap { $0.dayIndex == 0 ? $0.start : nil }
    }

    @Test("Adolescent lessons go into the turn first; the others fill the day around them")
    func intoTheTurn() {
        let list = [
            Self.item("upper 1", [Self.ava], length: 45), Self.item("upper 2", [Self.ava], length: 45),
            Self.item("upper 3", [Self.ava], length: 45),
            Self.item("sarahs", [Self.sara, Self.tiffy]), Self.item("baila", [Self.baila])
        ]
        let result = UpNextTiming.schedule(list, days: [Self.day()], nowMinute: nil)
        #expect(start(result, "sarahs") == Self.minute(10, 15))
        #expect(start(result, "baila") == Self.minute(10, 35))
        #expect(start(result, "upper 1") == Self.minute(8, 45))
        #expect(start(result, "upper 2") == Self.minute(9, 30))
        // Past the two adolescent lessons, not into them.
        #expect(start(result, "upper 3") == Self.minute(10, 55))
    }

    @Test("A mixed group with an upper child goes into the turn too")
    func mixedGroup() {
        let list = [Self.item("upper", [Self.ava], length: 100), Self.item("mixed", [Self.ava, Self.sara])]
        let result = UpNextTiming.schedule(list, days: [Self.day()], nowMinute: nil)
        #expect(start(result, "mixed") == Self.minute(10, 15))
        #expect(start(result, "upper") == Self.minute(10, 35))
    }

    @Test("What doesn't fit in the turn flows on like any lesson")
    func overflowFlows() {
        let list = [
            Self.item("first", [Self.sara], length: 30), Self.item("second", [Self.baila], length: 30)
        ]
        let result = UpNextTiming.schedule(list, days: [Self.day()], nowMinute: nil)
        #expect(start(result, "first") == Self.minute(10, 15))
        #expect(start(result, "second") == Self.minute(8, 45))
    }

    @Test("A lesson steps around its children's group inside the turn")
    func kodeshInsideTheTurn() {
        let kodesh = UpNextBusy(
            start: Self.minute(10, 15), end: Self.minute(10, 30), title: "Kodesh", children: [Self.sara]
        )
        let list = [Self.item("sara", [Self.sara])]
        let result = UpNextTiming.schedule(list, days: [Self.day(kodesh: kodesh)], nowMinute: nil)
        #expect(start(result, "sara") == Self.minute(10, 30))
    }

    @Test("Today, the turn starts no earlier than now")
    func turnAfterNow() {
        let list = [Self.item("sara", [Self.sara])]
        let result = UpNextTiming.schedule(list, days: [Self.day()], nowMinute: Self.minute(10, 30))
        #expect(start(result, "sara") == Self.minute(10, 30))
    }

    @Test("The day's end line falls below a lesson placed in the turn")
    func endLineBelowTheTurn() {
        // Hour-long upper lessons fill the morning around the turn; the third
        // doesn't fit before clean-up, but the adolescents' lesson after it
        // in the list is still today, so the line goes below it.
        var day = Self.day()
        day.cleanUp = Self.minute(11, 30)
        let list = [
            Self.item("upper 1", [Self.ava], length: 60), Self.item("upper 2", [Self.ava], length: 60),
            Self.item("upper 3", [Self.ava], length: 60), Self.item("sara", [Self.sara])
        ]
        let result = UpNextTiming.schedule(list, days: [day], nowMinute: nil)
        #expect(start(result, "sara") == Self.minute(10, 15))
        #expect(result.firstDayEndsBefore == 4)
    }
}
