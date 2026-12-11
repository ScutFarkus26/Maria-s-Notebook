import Foundation
import Testing
@testable import CosmicDaybook

/// Plan "Up next running list", step 2: the timing rule turns the running
/// list into times, stepping around blocks and busy children, moving whole
/// groups, stopping at clean-up and carrying the rest to the next day.
@Suite("Up next timing rule")
struct UpNextTimingTests {
    private static let ava = "A"
    private static let ben = "B"
    private static let cal = "C"

    private static func minute(_ hour: Int, _ minute: Int = 0) -> Int { hour * 60 + minute }

    private static let monday = Date(timeIntervalSince1970: 1_797_000_000)
    private static let tuesday = monday.addingTimeInterval(86_400)
    private static let wednesday = monday.addingTimeInterval(2 * 86_400)

    /// Danny's day: 8:45 to 3:15, lunch 11:30-12:30, recess 12:30-1:00, quiet time 1:00-1:30.
    private static func day(_ date: Date = monday, lunch: Bool = true) -> UpNextTimingDay {
        var day = UpNextTimingDay(day: date, start: minute(8, 45), cleanUp: minute(15, 15))
        if lunch {
            day.classBlocks = [
                UpNextBusy(start: minute(11, 30), end: minute(12, 30), title: "Lunch"),
                UpNextBusy(start: minute(12, 30), end: minute(13), title: "Recess"),
                UpNextBusy(start: minute(13), end: minute(13, 30), title: "Quiet time")
            ]
        }
        return day
    }

    private static func item(
        _ id: String, _ children: Set<String>, length: Int = 30, state: UpNextTimingItem.State = .open,
        movedOff: Set<Date> = []
    ) -> UpNextTimingItem {
        UpNextTimingItem(id: id, children: children, length: length, state: state, movedOff: movedOff)
    }

    private func starts(_ result: UpNextTiming.Result) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: result.items.compactMap { $0.dayIndex == 0 ? ($0.id, $0.start) : nil })
    }

    // MARK: - The plain day

    @Test("Lessons run back to back from the day's start")
    func backToBack() {
        let list = [Self.item("1", [Self.ava]), Self.item("2", [Self.ben]), Self.item("3", [Self.cal])]
        let result = UpNextTiming.schedule(list, days: [Self.day()], nowMinute: nil)
        #expect(starts(result) == ["1": Self.minute(8, 45), "2": Self.minute(9, 15), "3": Self.minute(9, 45)])
        #expect(result.firstDayEndsBefore == nil)
        #expect(result.items.allSatisfy { $0.isEstimate })
    }

    @Test("Today starts no earlier than now")
    func startsAtNow() {
        let result = UpNextTiming.schedule(
            [Self.item("1", [Self.ava])], days: [Self.day()], nowMinute: Self.minute(9, 40)
        )
        #expect(starts(result)["1"] == Self.minute(9, 40))
    }

    @Test("A lesson's own length moves the ones after it")
    func ownLength() {
        let list = [Self.item("1", [Self.ava], length: 45), Self.item("2", [Self.ben])]
        let result = UpNextTiming.schedule(list, days: [Self.day()], nowMinute: nil)
        #expect(starts(result)["2"] == Self.minute(9, 30))
        #expect(result.item("1")?.end == Self.minute(9, 30))
    }

    // MARK: - Blocks

    @Test("Back-to-back blocks are stepped past together: lunch, recess and quiet time")
    func backToBackBlocks() {
        // 11:15 + 30 runs into lunch, so it waits for quiet time to end at 1:30.
        var day = Self.day()
        day.start = Self.minute(11, 15)
        let result = UpNextTiming.schedule([Self.item("1", [Self.ava])], days: [day], nowMinute: nil)
        #expect(starts(result)["1"] == Self.minute(13, 30))
        #expect(result.item("1")?.why == .steppedPast("Lunch"))
    }

    @Test("A lesson that fits before a block isn't moved")
    func fitsBeforeBlock() {
        var day = Self.day()
        day.start = Self.minute(11)
        let result = UpNextTiming.schedule([Self.item("1", [Self.ava])], days: [day], nowMinute: nil)
        #expect(starts(result)["1"] == Self.minute(11))
        #expect(result.item("1")?.why == nil)
    }

    @Test("A lesson longer than a gap steps past it, and one longer than any gap goes to another day")
    func longerThanGap() {
        var day = Self.day()
        day.start = Self.minute(9)
        day.classBlocks = [
            UpNextBusy(start: Self.minute(9, 20), end: Self.minute(9, 30), title: "Assembly"),
            UpNextBusy(start: Self.minute(10), end: Self.minute(15, 30), title: "Trip")
        ]
        let result = UpNextTiming.schedule(
            [Self.item("1", [Self.ava], length: 40), Self.item("2", [Self.ben], length: 20)],
            days: [day, Self.day(Self.tuesday)], nowMinute: nil
        )
        // 40 minutes fits neither 9:00-9:20 nor 9:30-10:00: no room today, so the day ends.
        #expect(result.item("1")?.dayIndex == 1)
        #expect(result.item("1")?.start == Self.minute(8, 45))
        #expect(result.firstDayEndsBefore == 0)
        // Everything after the first lesson that didn't fit goes to the next day too.
        #expect(result.item("2")?.dayIndex == 1)
        #expect(result.item("2")?.start == Self.minute(9, 25))
    }

    @Test("The guide's own turn is stepped past")
    func guideTurn() {
        var day = Self.day()
        day.guideBusy = [UpNextBusy(start: Self.minute(9), end: Self.minute(9, 40), title: "Adolescent room")]
        let result = UpNextTiming.schedule([Self.item("1", [Self.ava])], days: [day], nowMinute: nil)
        #expect(starts(result)["1"] == Self.minute(9, 40))
    }

    @Test("A child's group moves the whole lesson; others aren't moved by it")
    func childGroup() {
        var day = Self.day()
        day.childrenBusy = [
            UpNextBusy(start: Self.minute(9), end: Self.minute(9, 25), title: "Kodesh", children: [Self.ava])
        ]
        let result = UpNextTiming.schedule(
            [Self.item("1", [Self.ben]), Self.item("2", [Self.ava, Self.cal]), Self.item("3", [Self.ben])],
            days: [day], nowMinute: nil
        )
        #expect(starts(result)["1"] == Self.minute(8, 45))
        // 9:15 would overlap Ava's Kodesh group until 9:25: the whole group waits.
        #expect(starts(result)["2"] == Self.minute(9, 25))
        #expect(result.item("2")?.why == .steppedPast("Kodesh"))
        // The list order holds: nothing jumps into the gap.
        #expect(starts(result)["3"] == Self.minute(9, 55))
    }

    @Test("A child leaving early moves her group to the next day without ending the day for the others")
    func leavingEarly() {
        var day = Self.day()
        day.start = Self.minute(14)
        day.childrenBusy = [
            UpNextBusy(start: Self.minute(14, 15), end: 24 * 60, title: "leaving early", children: [Self.ava])
        ]
        let result = UpNextTiming.schedule(
            [Self.item("1", [Self.ava]), Self.item("2", [Self.ben])],
            days: [day, Self.day(Self.tuesday)], nowMinute: nil
        )
        #expect(result.item("1")?.dayIndex == 1)
        #expect(result.item("1")?.why == .awayRestOfDay("leaving early"))
        #expect(starts(result)["2"] == Self.minute(14))
        #expect(result.firstDayEndsBefore == nil)
    }

    // MARK: - Absent and moved

    @Test("A child absent moves her group to the next day; the others carry on")
    func absentMovesGroup() {
        var day = Self.day()
        day.absent = [Self.ava]
        let result = UpNextTiming.schedule(
            [Self.item("1", [Self.ava, Self.ben]), Self.item("2", [Self.cal])],
            days: [day, Self.day(Self.tuesday)], nowMinute: nil
        )
        #expect(result.item("1")?.dayIndex == 1)
        #expect(result.item("1")?.start == Self.minute(8, 45))
        #expect(result.item("1")?.why == .absent([Self.ava]))
        #expect(starts(result)["2"] == Self.minute(8, 45))
        // An absence doesn't end the day.
        #expect(result.firstDayEndsBefore == nil)
    }

    @Test("A group moved off the day at Start goes to the next day")
    func movedOff() {
        let result = UpNextTiming.schedule(
            [Self.item("1", [Self.ava], movedOff: [Self.monday]), Self.item("2", [Self.ben])],
            days: [Self.day(), Self.day(Self.tuesday)], nowMinute: nil
        )
        #expect(result.item("1")?.dayIndex == 1)
        #expect(result.item("1")?.why == .moved)
        #expect(starts(result)["2"] == Self.minute(8, 45))
    }

    @Test("The guide out means no lessons that day")
    func guideOut() {
        var day = Self.day()
        day.guideIsOut = true
        let result = UpNextTiming.schedule(
            [Self.item("1", [Self.ava])], days: [day, Self.day(Self.tuesday)], nowMinute: nil
        )
        #expect(result.item("1")?.dayIndex == 1)
    }

    // MARK: - Clean-up

    @Test("A lesson may start at clean-up exactly, not a minute after")
    func cleanUpEdge() {
        var day = Self.day(lunch: false)
        day.start = Self.minute(14, 45)
        let result = UpNextTiming.schedule(
            [Self.item("1", [Self.ava]), Self.item("2", [Self.ben]), Self.item("3", [Self.cal])],
            days: [day, Self.day(Self.tuesday)], nowMinute: nil
        )
        #expect(starts(result)["1"] == Self.minute(14, 45))
        #expect(starts(result)["2"] == Self.minute(15, 15))
        #expect(result.item("3")?.dayIndex == 1)
        #expect(result.firstDayEndsBefore == 2)
    }

    @Test("Now past clean-up sends every open lesson to the next school day")
    func nowPastCleanUp() {
        let result = UpNextTiming.schedule(
            [Self.item("1", [Self.ava]), Self.item("2", [Self.ben])],
            days: [Self.day(), Self.day(Self.tuesday)], nowMinute: Self.minute(15, 30)
        )
        #expect(result.item("1")?.dayIndex == 1)
        #expect(result.item("2")?.dayIndex == 1)
        #expect(result.item("2")?.start == Self.minute(9, 15))
        #expect(result.firstDayEndsBefore == 0)
    }

    @Test("Lessons past every day given have no day")
    func pastTheLastDay() {
        var day = Self.day(lunch: false)
        day.start = Self.minute(15)
        let result = UpNextTiming.schedule(
            [Self.item("1", [Self.ava]), Self.item("2", [Self.ben])], days: [day], nowMinute: nil
        )
        #expect(result.item("1")?.dayIndex == 0)
        #expect(result.item("2")?.dayIndex == nil)
    }

    @Test("No school days: nothing is placed")
    func noDays() {
        let result = UpNextTiming.schedule([Self.item("1", [Self.ava])], days: [], nowMinute: Self.minute(9))
        #expect(result.item("1")?.dayIndex == nil)
        #expect(result.firstDayEndsBefore == nil)
    }

    @Test("The next day takes the carried lessons first, from its own start")
    func carriedFirst() {
        var monday = Self.day(lunch: false)
        monday.start = Self.minute(15)
        var tuesday = Self.day(Self.tuesday)
        tuesday.start = Self.minute(9)
        let result = UpNextTiming.schedule(
            [Self.item("1", [Self.ava]), Self.item("2", [Self.ben]), Self.item("3", [Self.cal])],
            days: [monday, tuesday, Self.day(Self.wednesday)], nowMinute: nil
        )
        #expect(result.item("2")?.dayIndex == 1)
        #expect(result.item("2")?.start == Self.minute(9))
        #expect(result.item("3")?.start == Self.minute(9, 30))
    }

    // MARK: - Started and given

    @Test("A started lesson holds the rest until Given, longer while it runs on")
    func startedHolds() {
        let list = [
            Self.item("1", [Self.ava], state: .started(minute: Self.minute(9, 22))),
            Self.item("2", [Self.ben])
        ]
        // Now 9:40: Addition started at 9:22 runs to 9:52, so the next is at 9:52.
        let onTime = UpNextTiming.schedule(list, days: [Self.day()], nowMinute: Self.minute(9, 40))
        #expect(onTime.item("1")?.start == Self.minute(9, 22))
        #expect(onTime.item("1")?.isEstimate == false)
        #expect(starts(onTime)["2"] == Self.minute(9, 52))
        // Now 10:05, still not given: the next waits for now.
        let runningOn = UpNextTiming.schedule(list, days: [Self.day()], nowMinute: Self.minute(10, 5))
        #expect(starts(runningOn)["2"] == Self.minute(10, 5))
    }

    @Test("Given lessons sit where they happened, and the day goes on from when the last ended")
    func givenSits() {
        let list = [
            Self.item("1", [Self.ava], state: .given(start: Self.minute(8, 45), end: Self.minute(9, 20))),
            Self.item("2", [Self.ben], state: .given(start: nil, end: Self.minute(9, 50))),
            Self.item("3", [Self.cal])
        ]
        let result = UpNextTiming.schedule(list, days: [Self.day()], nowMinute: Self.minute(9, 30))
        #expect(result.item("2")?.start == Self.minute(9, 20))
        #expect(starts(result)["3"] == Self.minute(9, 50))
    }

    @Test("Each step moves forward: a zero-length block or lesson can't loop")
    func noLoop() {
        var day = Self.day()
        day.classBlocks.append(UpNextBusy(start: Self.minute(9), end: Self.minute(9), title: "Nothing"))
        let result = UpNextTiming.schedule(
            [Self.item("1", [Self.ava], length: 0), Self.item("2", [Self.ben])], days: [day], nowMinute: nil
        )
        #expect(result.item("1")?.dayIndex == 0)
        #expect(result.item("2")?.dayIndex == 0)
    }
}
