import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The redesigned roster (students essentials 2026-12-04, item 12): one
/// overdue rule, observations of the child herself, the header and level
/// counts, the Today column's words, and the columns' batch reads.
@Suite("Students roster redesign")
@MainActor
struct StudentsRosterRedesignTests {

    private let calendar = AppCalendar.shared

    private func day(_ month: Int, _ day: Int, hour: Int = 10, minute: Int = 0) throws -> Date {
        let components = DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute)
        return try #require(calendar.date(from: components))
    }

    // MARK: - The overdue rule

    @Test("Overdue: no lesson in 5 school days (or none this year), or no observation in 3 weeks")
    func overdueRule() throws {
        #expect(RosterSignalRules.isLessonOverdue(schoolDaysSinceLesson: nil))
        #expect(RosterSignalRules.isLessonOverdue(schoolDaysSinceLesson: 5))
        #expect(RosterSignalRules.isLessonOverdue(schoolDaysSinceLesson: 12))
        #expect(!RosterSignalRules.isLessonOverdue(schoolDaysSinceLesson: 4))
        #expect(!RosterSignalRules.isLessonOverdue(schoolDaysSinceLesson: 0))

        let now = try day(12, 4)
        let twentyDays = try #require(calendar.date(byAdding: .day, value: -20, to: now))
        let threeWeeks = try #require(calendar.date(byAdding: .day, value: -21, to: now))
        #expect(RosterSignalRules.isObservationOverdue(nil, now: now, calendar: calendar))
        #expect(!RosterSignalRules.isObservationOverdue(twentyDays, now: now, calendar: calendar))
        #expect(RosterSignalRules.isObservationOverdue(threeWeeks, now: now, calendar: calendar))

        let lesson = StudentSignals.LastLesson(name: "Clauses", area: "Language", date: now, schoolDays: 7)
        var signals = StudentSignals(presence: .here, lastLesson: lesson, lastObserved: now)
        #expect(signals.isLessonOverdue)
        #expect(!signals.isObservationOverdue(now: now, calendar: calendar))
        #expect(signals.isOverdue(now: now, calendar: calendar))
        signals.lastLesson = StudentSignals.LastLesson(name: "Clauses", area: "Language", date: now, schoolDays: 2)
        #expect(!signals.isOverdue(now: now, calendar: calendar))
        signals.lastObserved = threeWeeks
        #expect(signals.isOverdue(now: now, calendar: calendar))
    }

    @Test("The pill's one tag: out today, then a meeting this week, then a birthday")
    func pillTag() throws {
        let now = try day(12, 4) // a Friday
        let tuesday = try #require(calendar.date(byAdding: .day, value: 4, to: now))
        var signals = StudentSignals(presence: .here)
        func tag() -> RosterPillTag? {
            RosterSignalText.pillTag(signals, birthdays: ["Birthday Wed"], now: now, calendar: calendar)
        }
        #expect(tag() == .init(text: "Birthday Wed", kind: .birthday))
        signals.meetingDay = tuesday
        #expect(tag() == .init(text: "Meeting Tue", kind: .meeting))
        signals.meetingDay = now
        #expect(tag() == .init(text: "Meeting today", kind: .meeting))
        // Further out than the coming six days: no meeting tag.
        signals.meetingDay = calendar.date(byAdding: .day, value: 7, to: now)
        #expect(tag() == .init(text: "Birthday Wed", kind: .birthday))
        signals.presence = .absent
        #expect(tag() == .init(text: "Out today", kind: .out))
        signals.presence = .leftEarly(at: nil)
        #expect(tag() == .init(text: "Out today", kind: .out))
        #expect(RosterSignalText.pillTag(
            StudentSignals(presence: .unmarked), birthdays: [], now: now, calendar: calendar
        ) == nil)

        #expect(RosterSignalText.overdueLegend
            == "means overdue: no lesson in 5+ school days, no observation in 3+ weeks, "
            + "or a meeting past her rhythm.")
    }

    @Test("A meeting past her rhythm makes her overdue")
    func meetingDueIsOverdue() throws {
        let now = try day(12, 4)
        let nineDaysAgo = try #require(calendar.date(byAdding: .day, value: -9, to: now))
        let recent = StudentSignals.LastLesson(name: "Clauses", area: "Language", date: now, schoolDays: 1)
        var due = StudentSignals(presence: .here, lastLesson: recent, lastObserved: now)
        #expect(!due.isOverdue(now: now, calendar: calendar))
        due.meeting = MeetingRhythm.status(
            lastHeld: nineDaysAgo, schoolDaysSince: 12, choice: .standard, isNew: false, epoch: nil
        )
        #expect(due.isMeetingDue)
        #expect(due.isOverdue(now: now, calendar: calendar))
        due.meeting = MeetingRhythm.status(
            lastHeld: nineDaysAgo, schoolDaysSince: 3, choice: .standard, isNew: false, epoch: nil
        )
        #expect(!due.isOverdue(now: now, calendar: calendar))
    }

    // MARK: - Today

    @Test("Today's marks: here, late with the time, absent, left early, and not yet marked")
    func todayMapping() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let arrived = try day(12, 4, hour: 9, minute: 20)
        let left = try day(12, 4, hour: 13, minute: 15)
        let ids = (0..<5).map { _ in UUID() }
        let statuses: [AttendanceStatus] = [.present, .tardy, .absent, .leftEarly, .unmarked]
        var records: [CDAttendanceRecord] = []
        for (id, status) in zip(ids, statuses) {
            let record = CoreDataTestHelpers.seedAttendance(in: context, studentID: id)
            record.statusRaw = status.rawValue
            record.markedAt = status == .tardy || status == .leftEarly ? arrived : nil
            record.leftAt = status == .leftEarly ? left : nil
            records.append(record)
        }
        let (presence, taken) = StudentsViewModel.presence(from: records)
        #expect(taken)
        #expect(presence[ids[0]] == .here)
        #expect(presence[ids[1]] == .late(arrived: arrived))
        #expect(presence[ids[2]] == .absent)
        #expect(presence[ids[3]] == .leftEarly(at: left))
        #expect(presence[ids[4]] == .unmarked)
    }

    // MARK: - Counts

    @Test("Counts: the class, who's here (late counts, left early doesn't), and each level; Lower only under All")
    func counts() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let students = [
            CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada", level: .upper),
            CoreDataTestHelpers.seedStudent(in: context, firstName: "Ben", level: .upper),
            CoreDataTestHelpers.seedStudent(in: context, firstName: "Cy", level: .upper),
            CoreDataTestHelpers.seedStudent(in: context, firstName: "Dee", level: .adolescent),
            CoreDataTestHelpers.seedStudent(in: context, firstName: "Eli", level: .lower)
        ]
        let ids = students.compactMap(\.id)
        let presence: [UUID: StudentSignals.Presence] = [
            ids[0]: .here, ids[1]: .late(arrived: nil), ids[2]: .absent, ids[3]: .leftEarly(at: nil)
        ]
        let counts = RosterCounts.make(
            enrolled: students, presence: { presence[$0] ?? .unmarked }, attendanceTaken: true, isSchoolDay: true
        )
        #expect(counts.inClass == 5)
        #expect(counts.hereToday == 2)
        #expect(counts.count(for: .all) == 5)
        #expect(counts.count(for: .upper) == 3)
        #expect(counts.count(for: .adolescent) == 1)
        #expect(StudentsFilter.allCases == [.all, .upper, .adolescent])

        // Filters the roster no longer offers read as All.
        for stored in ["lower", "presentNow", "presentToday", "dueForLesson", "withdrawn", "all", ""] {
            #expect(StudentsFilter(storageValue: stored) == .all, "\(stored)")
        }
        #expect(StudentsFilter(storageValue: "upper") == .upper)
        #expect(StudentsFilter(storageValue: "adolescent") == .adolescent)
        #expect(RosterSignalText.formerLink(16) == "Former students (16)")
    }

    // MARK: - Observations

    @Test("Observed counts her own notes and group notes naming her, never the whole class's lesson notes")
    func observationIsChildSpecific() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let ada = try #require(CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada").id)
        let ben = try #require(CoreDataTestHelpers.seedStudent(in: context, firstName: "Ben").id)
        let cyra = try #require(CoreDataTestHelpers.seedStudent(in: context, firstName: "Cy").id)
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Clauses", area: "Language")
        let base = try day(11, 2)

        let own = CoreDataTestHelpers.seedNote(in: context, body: "Read to a friend")
        own.scope = .student(ada)
        own.createdAt = base

        let group = CoreDataTestHelpers.seedNote(in: context, body: "Worked on clauses together")
        group.scope = .students([ada, ben])
        group.createdAt = base.addingTimeInterval(3600)

        // A note on a lesson given to the whole class: about the class, not any child.
        let wholeClass = CoreDataTestHelpers.seedNote(in: context, body: "Everyone found the subject")
        wholeClass.scope = .all
        wholeClass.lessonID = lesson.id?.uuidString
        wholeClass.createdAt = base.addingTimeInterval(7200)
        #expect(CoreDataTestHelpers.save(context))

        let latest = StudentsViewModel.latestObservationDates(for: [ada, ben, cyra], in: context)
        #expect(latest[ada] == base.addingTimeInterval(3600))
        #expect(latest[ben] == base.addingTimeInterval(3600))
        #expect(latest[cyra] == nil)
    }

    // MARK: - Batch reads

    @Test("Last lessons and booked meetings are read for the whole class")
    func batchReads() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let ada = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada", level: .upper)
        let ben = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ben", level: .upper)
        let cy = CoreDataTestHelpers.seedStudent(in: context, firstName: "Cy", level: .upper)
        let adaID = try #require(ada.id)
        let benID = try #require(ben.id)
        let cyID = try #require(cy.id)
        let clauses = CoreDataTestHelpers.seedLesson(in: context, name: "Clauses", area: "Language")
        let given = PresentationFactory.makeDraft(lesson: clauses, students: [ada], context: context)
        given.state = .presented
        given.presentedAt = Date()
        let today = calendar.startOfDay(for: Date())
        let inTwo = AppCalendar.addingDays(2, to: today)
        // Ada's own meeting in two days, a group booking with Ada and Ben
        // tomorrow, and one for Cy too far out to show.
        MeetingScheduler.scheduleMeeting(studentID: adaID, date: inTwo, context: context)
        MeetingScheduler.scheduleGroupMeeting(
            participantIDs: [adaID, benID], date: AppCalendar.addingDays(1, to: today), context: context
        )
        MeetingScheduler.scheduleMeeting(studentID: cyID, date: AppCalendar.addingDays(9, to: today), context: context)
        #expect(CoreDataTestHelpers.save(context))

        let viewModel = StudentsViewModel()
        viewModel.loadDataOnDemand(viewContext: context, calendar: calendar, students: [ada, ben, cy])

        let adaSignals = viewModel.signals(for: adaID)
        #expect(adaSignals.lastLesson?.name == "Clauses")
        #expect(adaSignals.lastLesson?.area == "Language")
        #expect(adaSignals.schoolDaysSinceLesson == 0)
        #expect(adaSignals.meetingDay == AppCalendar.addingDays(1, to: today))

        let benSignals = viewModel.signals(for: benID)
        #expect(benSignals.lastLesson == nil)
        #expect(benSignals.isLessonOverdue)
        #expect(benSignals.meetingDay == AppCalendar.addingDays(1, to: today))
        #expect(viewModel.signals(for: cyID).meetingDay == nil)
    }
}
