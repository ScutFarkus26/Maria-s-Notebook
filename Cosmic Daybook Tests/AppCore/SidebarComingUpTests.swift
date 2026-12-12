import Foundation
import Testing
@testable import CosmicDaybook

/// The sidebar's Coming up lines: day order, the no-school line before the
/// day's events and meetings, at most five, and nothing when nothing's coming.
@Suite("Sidebar Coming up")
@MainActor
struct SidebarComingUpTests {
    private let calendar = AppCalendar.shared
    private var monday: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)) ?? Date()
    }

    private func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: monday) ?? monday
    }

    @Test("Nothing coming: no lines, so the panel hides")
    func emptyWhenNothingComing() {
        #expect(SidebarComingUp.items(meetings: [], events: [], noSchoolDays: []).isEmpty)
    }

    @Test("Lines go by day; on one day the day off, then events, then meetings")
    func orderByDayThenKind() {
        let child = UUID()
        let items = SidebarComingUp.items(
            meetings: [.init(day: day(1), studentIDs: [child], names: ["Leora F"])],
            events: [.init(day: day(1), text: "Field trip"), .init(day: day(0), text: "Assembly")],
            noSchoolDays: [.init(day: day(1), reason: "Teacher day")]
        )
        #expect(items.map(\.text) == ["Assembly", "Teacher day", "Field trip", "Meeting with Leora F"])
        #expect(items.last?.target == .student(child))
        #expect(items.first?.target == .schoolCalendar)
    }

    @Test("At most five lines")
    func capsAtFive() {
        let events = (0..<8).map { WholeClassEvents.Event(day: day($0), text: "Event \($0)") }
        let items = SidebarComingUp.items(meetings: [], events: events, noSchoolDays: [])
        #expect(items.count == SidebarComingUp.limit)
        #expect(items.map(\.text) == (0..<5).map { "Event \($0)" })
    }

    @Test("A break of several days is one line on its first day")
    func breakIsOneLine() {
        let items = SidebarComingUp.items(
            meetings: [], events: [],
            noSchoolDays: [day(4), day(7), day(8)].map { .init(day: $0, reason: "Winter break") }
        )
        #expect(items.map(\.text) == ["Winter break begins"])
        #expect(items.first?.day == calendar.startOfDay(for: day(4)))
    }
}
