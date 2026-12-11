import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Booked meetings in Today's running order (plan "Today in two halves",
/// Danny's answer of 2026-12-10): a meeting sits among the lessons, keeps the
/// place it was saved in, and a new one lands after the lesson you're on.
@Suite("Today running order")
@MainActor
struct TodayRunningOrderTests {

    private let marker = TodayRunningOrder.afternoonMarkerID

    /// A lesson or meeting, as a bare id.
    private struct Row: Identifiable, Equatable {
        let id: UUID
    }

    /// `open` are the lessons not yet given.
    private func place(
        _ meetings: [UUID],
        into halves: TodayDayHalves.Split<UUID>,
        saved: [UUID],
        open: Set<UUID>,
        now: DayPeriod = .morning
    ) -> TodayRunningOrder.Placement<UUID> {
        let rows = TodayRunningOrder.place(
            meetings: meetings.map(Row.init),
            into: .init(morning: halves.morning.map(Row.init), afternoon: halves.afternoon.map(Row.init)),
            savedIDs: saved,
            isOpenLesson: { open.contains($0.id) }, nowHalf: now
        )
        return .init(
            halves: .init(morning: rows.halves.morning.map(\.id), afternoon: rows.halves.afternoon.map(\.id)),
            placedNew: rows.placedNew
        )
    }

    private func ids(_ count: Int) -> [UUID] { (0..<count).map { _ in UUID() } }

    @Test("A new meeting lands right after the lesson you're on, and asks to be saved")
    func newMeetingFollowsTheOpenLesson() {
        let lessons = ids(3)
        let meeting = UUID()
        let placement = place(
            [meeting], into: .init(morning: [lessons[0], lessons[1]], afternoon: [lessons[2]]),
            saved: [], open: [lessons[1], lessons[2]]
        )
        #expect(placement.halves.morning == [lessons[0], lessons[1], meeting])
        #expect(placement.halves.afternoon == [lessons[2]])
        #expect(placement.placedNew)
    }

    @Test("With no lesson open, a new meeting goes to the end of the half it is now")
    func newMeetingWithNothingOpen() {
        let lessons = ids(2)
        let meeting = UUID()
        let placement = place(
            [meeting], into: .init(morning: [lessons[0]], afternoon: [lessons[1]]),
            saved: [], open: [], now: .afternoon
        )
        #expect(placement.halves.afternoon == [lessons[1], meeting])
    }

    @Test("A saved meeting keeps its place and its half")
    func savedMeetingKeepsItsPlace() {
        let lessons = ids(3)
        let meeting = UUID()
        let saved = [lessons[0], marker, lessons[1], meeting, lessons[2]]
        let placement = place(
            [meeting], into: .init(morning: [lessons[0]], afternoon: [lessons[1], lessons[2]]),
            saved: saved, open: Set(lessons)
        )
        #expect(placement.halves.morning == [lessons[0]])
        #expect(placement.halves.afternoon == [lessons[1], meeting, lessons[2]])
        #expect(placement.placedNew == false)
    }

    @Test("Meeting rows saved before the marker existed are a new meeting's, not a place")
    func oldMeetingRowsWithoutMarker() {
        let lessons = ids(2)
        let meeting = UUID()
        // The old Meetings section saved its rows after the lessons'.
        let placement = place(
            [meeting], into: .init(morning: [lessons[0], lessons[1]]),
            saved: [lessons[0], lessons[1], meeting], open: Set(lessons)
        )
        #expect(placement.halves.morning == [lessons[0], meeting, lessons[1]])
        #expect(placement.placedNew)
    }

    @Test("Once saved, a meeting stays put when the lesson before it is given")
    func meetingStaysWhenLessonIsGiven() {
        let lessons = ids(2)
        let meeting = UUID()
        let halves = TodayDayHalves.Split(morning: [lessons[0], lessons[1]])
        let first = place([meeting], into: halves, saved: [], open: Set(lessons))
        #expect(first.halves.morning == [lessons[0], meeting, lessons[1]])

        let saved = TodayRunningOrder.savedEntries(first.halves) { (AgendaItemType.lesson, $0) }.map(\.1)
        // Lesson 0 is given; the meeting doesn't hop behind lesson 1.
        let second = place([meeting], into: halves, saved: saved, open: [lessons[1]])
        #expect(second.halves.morning == [lessons[0], meeting, lessons[1]])
        #expect(second.placedNew == false)
    }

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
