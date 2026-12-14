import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Booked meetings in Today's running order (plan "Today in two halves",
/// Danny's answer of 2026-12-10): the day's saved order with its Afternoon
/// marker, and the halves' headings. Meetings go in by time since plan
/// "Meetings at times" (`MeetingPlacementTests`).
@Suite("Today running order")
@MainActor
struct TodayRunningOrderTests {

    private let marker = TodayRunningOrder.afternoonMarkerID

    private func ids(_ count: Int) -> [UUID] { (0..<count).map { _ in UUID() } }

    @Test("The saved order is the morning, the marker, then the afternoon")
    func savedEntriesCarryTheMarker() {
        let rows = ids(3)
        let entries = TodayRunningOrder.savedEntries(.init(morning: [rows[0]], afternoon: [rows[1], rows[2]])) {
            (AgendaItemType.lesson, $0)
        }
        #expect(entries.map(\.1) == [rows[0], marker, rows[1], rows[2]])
        #expect(entries[1].0 == .afternoonStart)
    }

    @Test("Saving and reading the day's order keeps meetings and the marker in one list")
    func roundTripThroughTheStore() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let day = AppCalendar.startOfDay(Date())
        let lesson = CDLessonAssignment(context: context)
        lesson.id = UUID()
        let meeting = CDScheduledMeeting(context: context)
        let items: [AgendaItem] = [.lesson(lesson), .meeting(meeting)]

        TodayAgendaBuilder.saveOrder(
            halves: .init(morning: [items[1]], afternoon: [items[0]]), day: day, context: context
        )

        #expect(TodayAgendaBuilder.savedOrderIDs(for: day, context: context) == [items[1].id, marker, items[0].id])
        let rows = context.safeFetch(CDFetchRequest(CDTodayAgendaOrder.self))
        #expect(rows.count(where: { $0.itemType == .afternoonStart }) == 1)
        // The lessons' list itself is unchanged by the meeting and marker rows.
        let agenda = TodayAgendaBuilder.buildAgenda(lessons: [lesson], day: day, context: context)
        #expect(agenda.map(\.id) == [items[0].id])
    }

    @Test("A lesson given today leaves Today's running list")
    func givenLessonLeavesTheList() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let day = AppCalendar.startOfDay(Date())
        let waiting = CDLessonAssignment(context: context)
        waiting.id = UUID()
        let given = CDLessonAssignment(context: context)
        given.id = UUID()
        given.state = .presented
        let viewModel = TodayViewModel(context: context)

        viewModel.setAgenda(lessons: [waiting, given], day: day)

        #expect(viewModel.agendaItems.map(\.id) == [waiting.id])
        #expect(viewModel.halves.all.map(\.id) == [waiting.id])
    }

    @Test("A meeting held today leaves the running list but stays in Done so far today")
    func heldMeetingLeavesTheList() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let held = CDStudentMeeting(context: context)
        held.studentID = UUID().uuidString
        held.date = Date()
        held.completed = true
        #expect(CoreDataTestHelpers.save(context))
        let viewModel = TodayViewModel(context: context)

        viewModel.reload()

        #expect(viewModel.completedMeetings.map(\.objectID) == [held.objectID])
        #expect(!viewModel.agendaItems.contains { if case .metMeeting = $0 { true } else { false } })
        #expect(!viewModel.halves.all.contains { if case .metMeeting = $0 { true } else { false } })
    }

    @Test("A half's heading counts its lessons and meetings")
    func headingCounts() {
        #expect(TodayDayHalves.countLine(0) == "Nothing planned")
        #expect(TodayDayHalves.countLine(3) == "3 lessons")
        #expect(TodayDayHalves.countLine(2, meetings: 1) == "2 lessons, 1 meeting")
        #expect(TodayDayHalves.countLine(0, meetings: 2) == "2 meetings")
    }

    @Test("Rest of the week is one line of lesson counts by school day")
    func restOfWeekLine() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        // Friday, December 11, 2026, then the weekend and Monday.
        let friday = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 12)))
        let saturday = friday.addingTimeInterval(86_400)
        let monday = friday.addingTimeInterval(3 * 86_400)
        let tiles: [UpNextTodayModel.PreviewTile] = [
            .init(id: friday, title: "", detail: "", isSchoolDay: true, lessonCount: 5),
            .init(id: saturday, title: "", detail: "No school", isSchoolDay: false),
            .init(id: monday, title: "", detail: "", isSchoolDay: true, lessonCount: 1)
        ]
        let fri = friday.formatted(.dateTime.weekday(.abbreviated))
        let mon = monday.formatted(.dateTime.weekday(.abbreviated))
        #expect(TodayRestOfWeek.line(tiles) == "5 \(fri) · 1 \(mon)")
        #expect(TodayRestOfWeek.line([]) == "Nothing planned yet")
    }
}
