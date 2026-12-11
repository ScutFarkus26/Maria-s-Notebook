import Foundation
import Testing
@testable import CosmicDaybook

/// `TodayDayHalves`: which half a lesson sits in on Today, and how a drag in
/// the one list with two heading rows becomes the two halves (plan "Today in
/// two halves", step 2). Plain values only; no store, no clock.
@Suite("Today in two halves")
struct TodayDayHalvesTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        return calendar
    }

    private func date(hour: Int, minute: Int = 0, second: Int = 0) -> Date {
        let parts = DateComponents(year: 2026, month: 12, day: 10, hour: hour, minute: minute, second: second)
        return calendar.date(from: parts) ?? Date()
    }

    // MARK: - Which half

    @Test("A set time decides the half: before noon is Morning")
    func setTimeDecides() {
        let morning = TodayDayHalves.half(
            setMinute: 10 * 60 + 30, scheduledFor: date(hour: 14), isGiven: false,
            pickHalf: .afternoon, presentedAt: nil, calendar: calendar
        )
        let afternoon = TodayDayHalves.half(
            setMinute: 13 * 60, scheduledFor: date(hour: 9), isGiven: false,
            pickHalf: .morning, presentedAt: nil, calendar: calendar
        )
        #expect(morning == .morning)
        #expect(afternoon == .afternoon)
    }

    @Test("Without a time, the calendar slot decides, so a dragged lesson stays where it was dropped")
    func slotDecidesOverThePick() {
        // Up next picked it for the morning, then it was dragged to the afternoon slot.
        let half = TodayDayHalves.half(
            setMinute: nil, scheduledFor: date(hour: 14, second: 3), isGiven: false,
            pickHalf: .morning, presentedAt: nil, calendar: calendar
        )
        #expect(half == .afternoon)
    }

    @Test("A lesson planned before the halves existed (midnight) is a morning lesson")
    func midnightIsMorning() {
        let half = TodayDayHalves.half(
            setMinute: nil, scheduledFor: date(hour: 0), isGiven: false,
            pickHalf: nil, presentedAt: nil, calendar: calendar
        )
        #expect(half == .morning)
    }

    @Test("A given lesson keeps Up next's half, else the half it was given in")
    func givenLessonKeepsItsHalf() {
        let picked = TodayDayHalves.half(
            setMinute: nil, scheduledFor: nil, isGiven: true,
            pickHalf: .afternoon, presentedAt: date(hour: 10), calendar: calendar
        )
        let unpicked = TodayDayHalves.half(
            setMinute: nil, scheduledFor: nil, isGiven: true,
            pickHalf: nil, presentedAt: date(hour: 13, minute: 40), calendar: calendar
        )
        #expect(picked == .afternoon)
        #expect(unpicked == .afternoon)
    }

    @Test("With nothing to go on, a lesson is a morning lesson")
    func defaultIsMorning() {
        let half = TodayDayHalves.half(
            setMinute: nil, scheduledFor: nil, isGiven: false,
            pickHalf: nil, presentedAt: nil, calendar: calendar
        )
        #expect(half == .morning)
    }

    // MARK: - Split and drag

    @Test("Splitting keeps each half's order")
    func splitKeepsOrder() {
        let split = TodayDayHalves.split(["a", "B", "c", "D"]) { $0.uppercased() == $0 ? .afternoon : .morning }
        #expect(split.morning == ["a", "c"])
        #expect(split.afternoon == ["B", "D"])
        #expect(split.all == ["a", "c", "B", "D"])
    }

    @Test("The list on screen is Morning heading, mornings, Afternoon heading, afternoons")
    func rowsOrder() {
        var split = TodayDayHalves.Split<String>()
        split.morning = ["a"]
        split.afternoon = ["b"]
        let ids = TodayDayHalves.rows(split).map { row -> String in
            switch row {
            case .heading(let half): half.label
            case .item(let item): item
            }
        }
        #expect(ids == ["Morning", "a", "Afternoon", "b"])
    }

    /// Rows: 0 Morning, 1 a, 2 b, 3 Afternoon, 4 c, 5 d.
    private var sample: TodayDayHalves.Split<String> {
        var split = TodayDayHalves.Split<String>()
        split.morning = ["a", "b"]
        split.afternoon = ["c", "d"]
        return split
    }

    @Test("A drag within a half reorders it and leaves the other alone")
    func dragWithinAHalf() {
        let moved = TodayDayHalves.moving(sample, fromOffsets: IndexSet(integer: 2), toOffset: 1)
        #expect(moved.morning == ["b", "a"])
        #expect(moved.afternoon == ["c", "d"])
    }

    @Test("A drag below the Afternoon heading moves a morning lesson to the afternoon")
    func dragAcrossToAfternoon() {
        let moved = TodayDayHalves.moving(sample, fromOffsets: IndexSet(integer: 1), toOffset: 5)
        #expect(moved.morning == ["b"])
        #expect(moved.afternoon == ["c", "a", "d"])
    }

    @Test("A drag above the Afternoon heading moves an afternoon lesson to the morning")
    func dragAcrossToMorning() {
        let moved = TodayDayHalves.moving(sample, fromOffsets: IndexSet(integer: 5), toOffset: 3)
        #expect(moved.morning == ["a", "b", "d"])
        #expect(moved.afternoon == ["c"])
    }

    @Test("A row dropped above the Morning heading is still a morning lesson")
    func dropAboveMorningHeading() {
        let moved = TodayDayHalves.moving(sample, fromOffsets: IndexSet(integer: 4), toOffset: 0)
        #expect(moved.morning == ["c", "a", "b"])
        #expect(moved.afternoon == ["d"])
    }
}
