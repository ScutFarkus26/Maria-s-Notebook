import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Plan "Done for the morning": what moves, room this afternoon, two in one
/// half, the move itself and its Undo.
@MainActor
@Suite("Today: done for the morning or the day")
struct TodayDoneForTests {

    private static func minute(_ hour: Int, _ minute: Int) -> Int { hour * 60 + minute }

    private static func timingDay(_ date: Date) -> UpNextTimingDay {
        var day = UpNextTimingDay(day: date, start: minute(8, 45), cleanUp: minute(15, 15))
        day.classBlocks = [UpNextBusy(start: minute(11, 30), end: minute(12, 30), title: "Lunch")]
        return day
    }

    private struct Fixture {
        let context: NSManagedObjectContext
        let coordinator: SaveCoordinator
        let ledger: UpNextLedger
        let today: Date
        let nextDay: Date
        let morning: CDLessonAssignment
        let spill: CDLessonAssignment
        let given: CDLessonAssignment
        let afternoon: CDLessonAssignment
        let meeting: CDScheduledMeeting
        let entry: CDYearPlanEntry
    }

    /// Wednesday 2026-12-16: two morning lessons (one has no room), one given,
    /// one in the afternoon, a meeting pinned at 10:00.
    private func makeFixture() throws -> Fixture {
        let context = try CoreDataTestHelpers.makeContext()
        let coordinator = SaveCoordinator()
        coordinator.suppressAlerts = true
        let today = try CoreDataTestHelpers.day("2026-12-16")
        let nextDay = try CoreDataTestHelpers.day("2026-12-17")
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Stamp Game", area: "Math", sequence: "Ops")
        let maya = CoreDataTestHelpers.seedStudent(in: context, firstName: "Maya")
        let theo = CoreDataTestHelpers.seedStudent(in: context, firstName: "Theo")
        let calendar = AppCalendar.shared
        let morningSlot = try #require(calendar.date(bySettingHour: 9, minute: 0, second: 0, of: today))
        let afternoonSlot = try #require(calendar.date(bySettingHour: 14, minute: 0, second: 0, of: today))
        let morning = PresentationFactory.makeScheduled(
            lesson: lesson, students: [maya], scheduledFor: morningSlot, context: context
        )
        let spill = PresentationFactory.makeScheduled(
            lesson: lesson, students: [theo], scheduledFor: morningSlot, context: context
        )
        let given = PresentationFactory.makeScheduled(
            lesson: lesson, students: [theo], scheduledFor: morningSlot, context: context
        )
        given.markPresented(at: morningSlot)
        let afternoon = PresentationFactory.makeScheduled(
            lesson: lesson, students: [maya], scheduledFor: afternoonSlot, context: context
        )
        let meeting = CDScheduledMeeting(context: context)
        meeting.id = UUID()
        meeting.studentID = try #require(maya.id).uuidString
        meeting.date = MeetingTime.date(day: today, minute: Self.minute(10, 0))
        let entry = CDYearPlanEntry(context: context)
        entry.studentID = try #require(theo.id).uuidString
        entry.lessonID = try #require(lesson.id).uuidString
        entry.sequenceGroupKey = "Math::Ops"
        entry.status = .promoted
        entry.promotedAssignmentID = try #require(spill.id).uuidString
        entry.plannedDate = today
        try context.save()
        return Fixture(
            context: context, coordinator: coordinator, ledger: .inMemory(), today: today, nextDay: nextDay,
            morning: morning, spill: spill, given: given, afternoon: afternoon, meeting: meeting, entry: entry
        )
    }

    private func halves(_ fixture: Fixture) -> TodayDayHalves.Split<AgendaItem> {
        var halves = TodayDayHalves.Split<AgendaItem>()
        halves.morning = [.lesson(fixture.morning), .lesson(fixture.spill), .lesson(fixture.given),
                          .meeting(fixture.meeting)]
        halves.afternoon = [.lesson(fixture.afternoon)]
        return halves
    }

    // MARK: - What moves

    @Test("The morning's open lessons and meetings move; given and started ones don't")
    func movingSkipsGivenAndStarted() throws {
        let fixture = try makeFixture()
        let halves = halves(fixture)
        let morning = TodayDoneFor.moving(.morning, halves: halves, started: [])
        #expect(morning.lessons == [fixture.morning, fixture.spill])
        #expect(morning.meetings == [fixture.meeting])

        let started = try #require(fixture.spill.id).uuidString.uppercased()
        #expect(TodayDoneFor.moving(.morning, halves: halves, started: [started]).lessons == [fixture.morning])

        let day = TodayDoneFor.moving(.day, halves: halves, started: [])
        #expect(day.lessons == [fixture.morning, fixture.spill, fixture.afternoon])
    }

    @Test("The afternoon starts when lunch ends, else at noon")
    func afternoonStart() throws {
        let date = try CoreDataTestHelpers.day("2026-12-16")
        #expect(TodayDoneFor.afternoonStart(Self.timingDay(date)) == Self.minute(12, 30))
        #expect(TodayDoneFor.afternoonStart(UpNextTimingDay(day: date, start: 525, cleanUp: 915)) == 720)
    }

    // MARK: - Room

    @Test("Moved lessons fill the afternoon from lunch's end; the one past clean-up has no room")
    func noRoomPastCleanUp() throws {
        let day = Self.timingDay(try CoreDataTestHelpers.day("2026-12-16"))
        let moving = (1...4).map { TodayDoneFor.Slot(id: "m\($0)", children: ["C\($0)"], length: 60) }
        let staying = [TodayDoneFor.Slot(id: "s", children: ["S"], length: 30)]
        // 12:30, 1:30, 2:30 fit; 3:30 is past 3:15.
        let none = TodayDoneFor.noRoom(moving: moving, staying: staying, day: day, nowMinute: Self.minute(10, 40))
        #expect(none == ["m4"])
        // Time is the only limit: the same child twice still fits.
        let same = (1...2).map { TodayDoneFor.Slot(id: "m\($0)", children: ["C"], length: 30) }
        #expect(TodayDoneFor.noRoom(moving: same, staying: [], day: day, nowMinute: 600).isEmpty)
    }

    @Test("A child with two lessons this afternoon is named; a special case's child isn't")
    func doubles() {
        let moved = TodayDoneFor.Group(id: "a", lessonName: "Fractions", children: ["X", "Y"])
        let there = TodayDoneFor.Group(id: "b", lessonName: "Homophones", children: ["X", "Z"])
        let result = TodayDoneFor.doubles(
            moving: [moved], others: [there], names: ["X": "Tzofia S"], when: "this afternoon"
        )
        #expect(result.lines == ["Tzofia S would have Fractions and Homophones this afternoon."])
        #expect(result.ids == ["a"])
        let allowed = TodayDoneFor.doubles(
            moving: [moved], others: [there], names: [:], allowed: ["X"], when: "this afternoon"
        )
        #expect(allowed.lines.isEmpty)
    }

    // MARK: - Moving

    @Test("Done for the Morning: lessons to the afternoon, no-room to the next school day, Undo puts all back")
    func morningMoveAndUndo() throws {
        let fixture = try makeFixture()
        let calendar = AppCalendar.shared
        let morningBefore = fixture.morning.scheduledFor
        var proposal = TodayDoneFor.Proposal(
            kind: .morning, today: fixture.today, nextDay: fixture.nextDay,
            lessons: [fixture.morning, fixture.spill], meetings: [fixture.meeting]
        )
        proposal.noRoom = [fixture.spill.objectID]

        let receipt = try TodayDoneFor.apply(
            proposal, ledger: fixture.ledger, context: fixture.context, saveCoordinator: fixture.coordinator
        )
        #expect(fixture.context.hasChanges == false)
        let moved = try #require(fixture.morning.scheduledFor)
        #expect(calendar.isDate(moved, inSameDayAs: fixture.today))
        #expect(DayPeriod(scheduledFor: moved) == .afternoon)
        #expect(fixture.spill.scheduledForDay == fixture.nextDay)
        #expect(fixture.entry.plannedDate == fixture.nextDay)
        #expect(fixture.given.isPresented)
        #expect(fixture.meeting.setMinute == nil)
        #expect(fixture.meeting.bookedDay == fixture.today)
        #expect(fixture.ledger.withRecords(in: fixture.context).morningOver(on: fixture.today))

        try TodayDoneFor.undo(
            receipt, ledger: fixture.ledger, context: fixture.context, saveCoordinator: fixture.coordinator
        )
        #expect(fixture.morning.scheduledFor == morningBefore)
        #expect(fixture.spill.scheduledForDay == fixture.today)
        #expect(fixture.entry.plannedDate == fixture.today)
        #expect(fixture.meeting.setMinute == Self.minute(10, 0))
        #expect(!fixture.ledger.withRecords(in: fixture.context).morningOver(on: fixture.today))
    }

    @Test("Done for the Day: everything to the next school day's morning, first on Up next's list")
    func dayMoveAndUndo() throws {
        let fixture = try makeFixture()
        let token = { (plan: CDLessonAssignment) in
            UpNextToken(
                planID: plan.id?.uuidString, lessonID: plan.resolvedLessonID.uuidString,
                children: plan.resolvedStudentIDs.map(\.uuidString)
            )
        }
        let other = UpNextToken(planID: nil, lessonID: UUID().uuidString, children: ["A"])
        var proposal = TodayDoneFor.Proposal(
            kind: .day, today: fixture.today, nextDay: fixture.nextDay,
            lessons: [fixture.spill, fixture.afternoon], meetings: [fixture.meeting]
        )
        proposal.currentOrder = [other, token(fixture.afternoon), token(fixture.spill)]
        proposal.tokens = [
            fixture.spill.objectID: token(fixture.spill), fixture.afternoon.objectID: token(fixture.afternoon)
        ]

        let receipt = try TodayDoneFor.apply(
            proposal, ledger: fixture.ledger, context: fixture.context, saveCoordinator: fixture.coordinator
        )
        for plan in [fixture.spill, fixture.afternoon] {
            #expect(plan.scheduledForDay == fixture.nextDay)
            #expect(DayPeriod(scheduledFor: try #require(plan.scheduledFor)) == .morning)
        }
        #expect(fixture.entry.plannedDate == fixture.nextDay)
        #expect(fixture.meeting.bookedDay == fixture.nextDay)
        #expect(fixture.meeting.setMinute == nil)
        let ledger = fixture.ledger.withRecords(in: fixture.context)
        #expect(ledger.listOrder.map(\.text) == [token(fixture.spill), token(fixture.afternoon), other].map(\.text))
        #expect(!ledger.morningOver(on: fixture.today))

        try TodayDoneFor.undo(
            receipt, ledger: fixture.ledger, context: fixture.context, saveCoordinator: fixture.coordinator
        )
        #expect(fixture.afternoon.scheduledForDay == fixture.today)
        #expect(fixture.meeting.bookedDay == fixture.today)
        #expect(fixture.entry.plannedDate == fixture.today)
        #expect(ledger.listOrder.isEmpty)
    }

    @Test("The next school day skips the weekend and a day off")
    func nextSchoolDaySkips() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let friday = try CoreDataTestHelpers.day("2026-12-18")
        let monday = try CoreDataTestHelpers.day("2026-12-21")
        let tuesday = try CoreDataTestHelpers.day("2026-12-22")
        let service = SchoolCalendarService.shared
        #expect(service.nextSchoolDaySync(after: friday, using: context) == monday)
        // A fresh store: the service keeps each store's days off once read.
        let withDayOff = try CoreDataTestHelpers.makeContext()
        let off = CDNonSchoolDay(context: withDayOff)
        off.date = monday
        try withDayOff.save()
        #expect(service.nextSchoolDaySync(after: friday, using: withDayOff) == tuesday)
    }

    // MARK: - Up next's timing

    @Test("Once the morning is over, Up next times today's lessons from noon")
    func morningOverTimesFromNoon() throws {
        let today = try CoreDataTestHelpers.day("2026-12-16")
        let now = try #require(AppCalendar.shared.date(bySettingHour: 9, minute: 0, second: 0, of: today))
        let pick = UpNextRunningListBuilder.Pick(
            lessonID: UUID().uuidString, lessonName: "Fractions", children: ["A"], childNames: "A"
        )
        let ledger = UpNextLedger.inMemory()
        let before = UpNextRunningListBuilder.build(
            picks: [pick], ledger: ledger, days: [Self.timingDay(today)], now: now, calendar: AppCalendar.shared
        )
        #expect(before.rows.first?.timed.start == Self.minute(9, 0))
        ledger.setMorningOver(true, on: today, today: today)
        let after = UpNextRunningListBuilder.build(
            picks: [pick], ledger: ledger, days: [Self.timingDay(today)], now: now, calendar: AppCalendar.shared
        )
        #expect(after.rows.first?.timed.start == Self.minute(12, 30))
        #expect(after.rows.first?.timed.dayIndex == 0)
    }
}
