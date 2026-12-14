import Foundation
import Testing
@testable import CosmicDaybook

/// Plans "Meetings at times" and "Up next in three layers" together: a child's
/// held meeting never lands in time a special case says she isn't available.
/// `UpNextTimingDays.days` applies the special cases before it holds meetings.
@Suite("Held meetings and isn't-available special cases")
@MainActor
struct MeetingsAndSpecialCasesTests {
    private static let ava = "A"
    private static let monday = Date(timeIntervalSince1970: 1_797_000_000)
    private static func minute(_ hour: Int, _ minute: Int = 0) -> Int { hour * 60 + minute }
    private let calendar = AppCalendar.shared

    /// 8:45 to 3:15, lunch 11:30-12:30.
    private func baseDay() -> UpNextTimingDay {
        var day = UpNextTimingDay(
            day: calendar.startOfDay(for: Self.monday), start: Self.minute(8, 45), cleanUp: Self.minute(15, 15)
        )
        day.classBlocks = [UpNextBusy(start: Self.minute(11, 30), end: Self.minute(12, 30), title: "Lunch")]
        return day
    }

    private func unavailable(_ part: UpNextException.Part) -> UpNextException {
        var exception = UpNextException(
            kind: .unavailable, children: [Self.ava], span: .oneDay,
            day: UpNextLedger.dayString(calendar.startOfDay(for: Self.monday))
        )
        exception.part = part
        return exception
    }

    @Test("Not available in the morning: her held meeting waits for the afternoon")
    func morningOut() throws {
        let ruled = UpNextTimingDays.withRules(baseDay(), exceptions: [unavailable(.morning)], calendar: calendar)
        var meetings = MeetingRequests()
        meetings.byDay[ruled.day] = [MeetingRequest(id: "H", children: [Self.ava], holdsTime: true, overdueBy: 3)]
        let placed = meetings.holding(on: ruled, calendar: calendar)
        let start = try #require(MeetingPlacement.held(in: placed.day)["H"])
        #expect(start >= ScheduleDayHalf.noon)
        #expect(start == Self.minute(12, 30))
    }

    @Test("Not available all day: her held meeting isn't placed that day")
    func allDayOut() {
        let ruled = UpNextTimingDays.withRules(baseDay(), exceptions: [unavailable(.allDay)], calendar: calendar)
        #expect(ruled.absent.contains(Self.ava))
        var meetings = MeetingRequests()
        meetings.byDay[ruled.day] = [MeetingRequest(id: "H", children: [Self.ava], holdsTime: true, overdueBy: 3)]
        let placed = meetings.holding(on: ruled, calendar: calendar)
        #expect(MeetingPlacement.held(in: placed.day)["H"] == nil)
    }

    @Test("With no special case the held meeting takes the first free stretch")
    func noSpecialCase() {
        let ruled = UpNextTimingDays.withRules(baseDay(), exceptions: [], calendar: calendar)
        var meetings = MeetingRequests()
        meetings.byDay[ruled.day] = [MeetingRequest(id: "H", children: [Self.ava], holdsTime: true, overdueBy: 3)]
        let placed = meetings.holding(on: ruled, calendar: calendar)
        #expect(MeetingPlacement.held(in: placed.day)["H"] == Self.minute(8, 45))
    }
}
