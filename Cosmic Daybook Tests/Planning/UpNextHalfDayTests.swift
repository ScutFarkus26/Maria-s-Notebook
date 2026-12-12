import Foundation
import Testing
@testable import CosmicDaybook

/// At most one lesson a child in each half of the day (Danny, 2026-12-11:
/// "No student should have two in the morning or two in the afternoon
/// unless I specifically ask for the lesson"): the timing rule keeps a
/// second morning lesson for the afternoon and a second afternoon one for
/// the next day, and leaves the morning's time to the others.
@Suite("Up next: one lesson a child each half day")
struct UpNextHalfDayTests {
    private static let ava = "A"
    private static let ben = "B"

    private static func minute(_ hour: Int, _ minute: Int = 0) -> Int { hour * 60 + minute }

    private static let monday = Date(timeIntervalSince1970: 1_797_000_000)

    private static func day(_ date: Date = monday) -> UpNextTimingDay {
        var day = UpNextTimingDay(day: date, start: minute(8, 45), cleanUp: minute(15, 15))
        day.classBlocks = [UpNextBusy(start: minute(11, 30), end: minute(12, 30), title: "Lunch")]
        return day
    }

    private static func item(_ id: String, _ children: Set<String>, length: Int = 30) -> UpNextTimingItem {
        UpNextTimingItem(id: id, children: children, length: length)
    }

    @Test("A second lesson waits for the afternoon; the others fill the morning")
    func secondWaitsForAfternoon() throws {
        let list = [
            Self.item("ava 1", [Self.ava]), Self.item("ava 2", [Self.ava]), Self.item("ben 1", [Self.ben])
        ]
        let result = UpNextTiming.schedule(list, days: [Self.day()], nowMinute: nil)
        #expect(result.item("ava 1")?.start == Self.minute(8, 45))
        #expect(result.item("ben 1")?.start == Self.minute(9, 15))
        let second = try #require(result.item("ava 2"))
        #expect(second.dayIndex == 0)
        #expect(second.start == Self.minute(12, 30))
    }

    @Test("A third lesson in a day goes to the next day")
    func thirdGoesToNextDay() {
        let list = [Self.item("1", [Self.ava]), Self.item("2", [Self.ava]), Self.item("3", [Self.ava])]
        let tuesday = Self.monday.addingTimeInterval(86_400)
        let result = UpNextTiming.schedule(list, days: [Self.day(), Self.day(tuesday)], nowMinute: nil)
        #expect(result.item("2")?.start == Self.minute(12, 30))
        #expect(result.item("3")?.dayIndex == 1)
        #expect(result.item("3")?.start == Self.minute(8, 45))
    }

    @Test("A lesson given this morning counts: the next one waits for the afternoon")
    func givenCounts() {
        let given = UpNextTimingItem(
            id: "given", children: [Self.ava], length: 30, state: .given(start: Self.minute(9), end: Self.minute(9, 30))
        )
        let list = [given, Self.item("next", [Self.ava])]
        let result = UpNextTiming.schedule(list, days: [Self.day()], nowMinute: Self.minute(9, 30))
        #expect(result.item("next")?.start == Self.minute(12, 30))
    }

    @Test("The running list says why a lesson moved to the next day")
    func reasonText() {
        let text = UpNextRunningWords.reason(.twiceInHalf([Self.ava], .afternoon), names: [Self.ava: "Ava S"])
        #expect(text == "Ava S already has a lesson this afternoon")
    }

    @Test("Planning a third lesson in a child's day asks first")
    func planQuestion() {
        let question = UpNextHalfDayCheck.question(
            planning: "Fractions", children: [Self.ava, Self.ben],
            plansThatDay: [("Homophones", [Self.ava]), ("Style", [Self.ava, Self.ben])],
            names: [Self.ava: "Tzofia", Self.ben: "Ora"]
        )
        #expect(question == "Tzofia already has Homophones and Style that day. "
            + "Fractions would make two in one half of the day. Plan it anyway?")
        let fine = UpNextHalfDayCheck.question(
            planning: "Fractions", children: [Self.ben], plansThatDay: [("Style", [Self.ava, Self.ben])], names: [:]
        )
        #expect(fine == nil)
    }
}
