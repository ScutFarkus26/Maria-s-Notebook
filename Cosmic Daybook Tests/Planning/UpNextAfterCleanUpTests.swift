import Foundation
import Testing
@testable import CosmicDaybook

/// After today's clean-up (found 2026-12-15): today's open plans wait for an
/// answer and take none of the next day's time, and the "doesn't fit" lines
/// stop.
@MainActor
@Suite("Up next after clean-up")
struct UpNextAfterCleanUpTests {
    private static func minute(_ hour: Int, _ minute: Int = 0) -> Int { hour * 60 + minute }

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }

    private static let monday = Date(timeIntervalSince1970: 1_797_033_600) // a midnight UTC
    private static let tuesday = monday.addingTimeInterval(86_400)

    private static func day(_ date: Date) -> UpNextTimingDay {
        UpNextTimingDay(day: date, start: minute(8, 45), cleanUp: minute(15, 15))
    }

    private static func item(_ id: String, _ child: String, planned: Date? = nil) -> UpNextTimingItem {
        UpNextTimingItem(id: id, children: [child], length: 30, plannedDay: planned)
    }

    @Test("At 9 PM, today's open plan takes none of tomorrow's time")
    func openPlanLeftOutOfTomorrow() {
        let items = [Self.item("plan", "A", planned: Self.monday), Self.item("pick", "B")]
        let result = UpNextRunningListBuilder.timeLeavingAnswersOut(
            items, hasPlan: [true, false], days: [Self.day(Self.monday), Self.day(Self.tuesday)],
            nowMinute: Self.minute(21), today: Self.monday
        )
        #expect(result.items[0].dayIndex == nil)
        #expect(result.items[0].why == .noRoom)
        #expect(result.items[1].dayIndex == 1)
        #expect(result.items[1].start == Self.minute(8, 45))
    }

    @Test("Before clean-up, today's open plan is timed as before")
    func beforeCleanUpUnchanged() {
        let items = [Self.item("plan", "A", planned: Self.monday), Self.item("pick", "B")]
        let days = [Self.day(Self.monday), Self.day(Self.tuesday)]
        let result = UpNextRunningListBuilder.timeLeavingAnswersOut(
            items, hasPlan: [true, false], days: days, nowMinute: Self.minute(10), today: Self.monday
        )
        #expect(result == UpNextTiming.schedule(items, days: days, nowMinute: Self.minute(10)))
        #expect(result.items[0].dayIndex == 0)
    }

    @Test("Past clean-up is today at or after clean-up only")
    func pastCleanUp() {
        let day = Self.day(Self.monday)
        let at = { (hour: Int) in Self.monday.addingTimeInterval(TimeInterval(hour * 3600)) }
        #expect(!UpNextTodayModel.isPastCleanUp(day, now: at(15), calendar: Self.calendar))
        #expect(UpNextTodayModel.isPastCleanUp(day, now: at(16), calendar: Self.calendar))
        #expect(!UpNextTodayModel.isPastCleanUp(day, now: Self.tuesday.addingTimeInterval(16 * 3600),
                                                calendar: Self.calendar))
        #expect(!UpNextTodayModel.isPastCleanUp(nil, now: at(16), calendar: Self.calendar))
    }
}
