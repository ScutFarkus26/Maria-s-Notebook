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

    @Test("An overdue value is said as well as shown")
    func overdueWording() throws {
        let now = try day(12, 4)
        let given = try day(11, 24)
        let lesson = StudentSignals.LastLesson(name: "Clauses", area: "Language", date: given, schoolDays: 7)
        #expect(RosterSignalText.lastLessonTitle(lesson) == "Clauses")
        #expect(RosterSignalText.lastLessonDetail(lesson, now: now, calendar: calendar) == "Language · 7 days ago")
        #expect(RosterSignalText.lastLessonSpoken(lesson, overdue: true, now: now, calendar: calendar)
            == "Last lesson Clauses, Language, 7 school days ago, overdue")

        let today = StudentSignals.LastLesson(name: "Clauses", area: "Language", date: now, schoolDays: 0)
        #expect(RosterSignalText.lastLessonDetail(today, now: now, calendar: calendar) == "Language · today")
        // A lesson from the weekend is not "today" on Monday.
        let saturday = StudentSignals.LastLesson(
            name: "Clauses", area: "Language", date: try day(11, 28), schoolDays: 0
        )
        #expect(RosterSignalText.lastLessonDetail(saturday, now: try day(11, 30), calendar: calendar)
            == "Language · 1 day ago")
        #expect(RosterSignalText.lastLessonTitle(nil) == "No lessons this year")

        let observed = try #require(calendar.date(byAdding: .day, value: -6, to: now))
        #expect(RosterSignalText.observed(observed, now: now, calendar: calendar) == "6 days ago")
        #expect(RosterSignalText.observed(nil, now: now, calendar: calendar) == "Never")
        let month = try #require(calendar.date(byAdding: .day, value: -28, to: now))
        #expect(RosterSignalText.observed(month, now: now, calendar: calendar) == "4 weeks ago")
        #expect(RosterSignalText.observedSpoken(month, overdue: true, now: now, calendar: calendar)
            == "Observed 4 weeks ago, overdue")
        #expect(RosterSignalText.work(0) == "—")
        #expect(RosterSignalText.work(2) == "2 open")
        #expect(RosterSignalText.overdueLegend
            == "means overdue: no lesson in 5+ school days, no observation in 3+ weeks, "
            + "or a meeting past her rhythm.")
    }

    @Test("Up next says when: today, tomorrow, a weekday this week, a date further out, or a missed plan")
    func upNextWhen() throws {
        let now = try day(12, 4) // a Friday
        func when(_ offset: Int) -> String? {
            RosterSignalText.when(calendar.date(byAdding: .day, value: offset, to: now), now: now, calendar: calendar)
        }
        #expect(when(0) == "today")
        #expect(when(1) == "tomorrow")
        #expect(when(6) == "Thu")
        #expect(when(10) == "Dec 14")
        #expect(when(-3) == "planned Dec 1")
        #expect(RosterSignalText.when(nil, now: now, calendar: calendar) == nil)

        let next = StudentUpNext.NextLesson(
            studentID: UUID(), lessonID: UUID(), lessonName: "Bead chains", subject: "Math",
            scheduledFor: nil, upNextDay: calendar.date(byAdding: .day, value: 6, to: now)
        )
        #expect(RosterSignalText.upNextDetail(next, now: now, calendar: calendar) == "Math · Thu")
        #expect(RosterSignalText.upNextSpoken(next, now: now, calendar: calendar)
            == "Up next Bead chains, Math, Thursday")
        #expect(RosterSignalText.upNextDetail(nil, now: now, calendar: calendar) == nil)
        #expect(RosterSignalText.upNextSpoken(nil, now: now, calendar: calendar) == "Nothing up next")
    }

    @Test("The compact row's line: today, then the next lesson, or the overdue last lesson and observation")
    func compactLine() throws {
        let now = try day(12, 4)
        let next = StudentUpNext.NextLesson(
            studentID: UUID(), lessonID: UUID(), lessonName: "Bead chains", subject: "Math",
            scheduledFor: nil, upNextDay: now
        )
        let recent = StudentSignals.LastLesson(name: "Clauses", area: "Language", date: now, schoolDays: 1)
        let fresh = StudentSignals(presence: .here, lastLesson: recent, lastObserved: now, nextLesson: next)
        let freshParts = RosterSignalText.compactParts(fresh, now: now, calendar: calendar)
        #expect(freshParts.today == "Here")
        #expect(freshParts.lesson == "Next: Bead chains today")
        #expect(!freshParts.lessonOverdue)
        #expect(freshParts.observation == nil)

        let nineDaysAgo = try #require(calendar.date(byAdding: .day, value: -9, to: now))
        let stale = StudentSignals.LastLesson(name: "Clauses", area: "Language", date: nineDaysAgo, schoolDays: 7)
        let overdue = StudentSignals(presence: .unmarked, lastLesson: stale, lastObserved: nil, nextLesson: next)
        let overdueParts = RosterSignalText.compactParts(overdue, now: now, calendar: calendar)
        #expect(overdueParts.today == nil)
        #expect(overdueParts.lesson == "Last lesson 7 days ago")
        #expect(overdueParts.lessonOverdue)
        #expect(overdueParts.observation == "Never observed")
        #expect(overdueParts.meeting == nil)

        // A meeting past her rhythm joins the line and marks the row overdue.
        var due = fresh
        due.meeting = MeetingRhythm.status(
            lastHeld: nineDaysAgo, schoolDaysSince: 12, choice: .standard, isNew: false, epoch: nil
        )
        #expect(due.isMeetingDue)
        #expect(due.isOverdue(now: now, calendar: calendar))
        #expect(RosterSignalText.compactParts(due, now: now, calendar: calendar).meeting == "Met 12 school days ago")
        due.meeting = MeetingRhythm.status(
            lastHeld: nineDaysAgo, schoolDaysSince: 3, choice: .standard, isNew: false, epoch: nil
        )
        #expect(!due.isOverdue(now: now, calendar: calendar))
        #expect(RosterSignalText.compactParts(due, now: now, calendar: calendar).meeting == nil)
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

    @Test("Today's words: always a word beside the color, with the time when there is one")
    func todayWording() throws {
        let arrived = try day(12, 4, hour: 9, minute: 20)
        let left = try day(12, 4, hour: 13, minute: 15)
        let clock = AttendanceClock.string(arrived)
        #expect(RosterSignalText.today(.here) == "Here")
        #expect(RosterSignalText.today(.late(arrived: arrived)) == "Late \(clock)")
        #expect(RosterSignalText.today(.late(arrived: nil)) == "Late")
        #expect(RosterSignalText.today(.absent) == "Absent")
        #expect(RosterSignalText.today(.leftEarly(at: left)) == "Left early \(AttendanceClock.string(left))")
        #expect(RosterSignalText.today(.unmarked) == "—")
        #expect(RosterSignalText.tone(.here) == .here)
        #expect(RosterSignalText.tone(.late(arrived: nil)) == .late)
        #expect(RosterSignalText.tone(.absent) == .absent)
        #expect(RosterSignalText.todaySpoken(.late(arrived: arrived)) == "Late today, arrived \(clock)")
        #expect(StudentSignals.Presence.late(arrived: nil).isHere)
        #expect(!StudentSignals.Presence.leftEarly(at: nil).isHere)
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
        #expect(RosterSignalText.subtitle(counts) == "5 in class · 2 here today")

        var notTaken = counts
        notTaken.attendanceTaken = false
        #expect(RosterSignalText.subtitle(notTaken) == "5 in class · attendance not taken yet")
        notTaken.isSchoolDay = false
        #expect(RosterSignalText.subtitle(notTaken) == "5 in class")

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

    @Test("Last lesson, up next and open work are read for the whole class, with names and areas")
    func batchReads() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let ada = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada", level: .upper)
        let ben = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ben", level: .upper)
        let adaID = try #require(ada.id)
        let benID = try #require(ben.id)
        let clauses = CoreDataTestHelpers.seedLesson(in: context, name: "Clauses", area: "Language")
        let chains = CoreDataTestHelpers.seedLesson(in: context, name: "Bead chains", area: "Math")
        let given = PresentationFactory.makeDraft(lesson: clauses, students: [ada], context: context)
        given.state = .presented
        given.presentedAt = Date()
        _ = PresentationFactory.makeScheduled(
            lesson: chains, students: [ada, ben], scheduledFor: AppCalendar.addingDays(1, to: Date()), context: context
        )
        let second = try seedWork(in: context, ada: adaID, ben: benID, lesson: clauses)
        #expect(CoreDataTestHelpers.save(context))

        let viewModel = StudentsViewModel()
        viewModel.readsUpNext = false
        viewModel.loadDataOnDemand(viewContext: context, calendar: calendar, students: [ada, ben])

        let adaSignals = viewModel.signals(for: adaID)
        #expect(adaSignals.lastLesson?.name == "Clauses")
        #expect(adaSignals.lastLesson?.area == "Language")
        #expect(adaSignals.schoolDaysSinceLesson == 0)
        #expect(adaSignals.nextLesson?.lessonName == "Bead chains")
        #expect(adaSignals.nextLesson?.subject == "Math")
        #expect(adaSignals.openWorkCount == 2)

        let benSignals = viewModel.signals(for: benID)
        #expect(benSignals.lastLesson == nil)
        #expect(benSignals.isLessonOverdue)
        #expect(benSignals.nextLesson?.lessonName == "Bead chains")
        #expect(benSignals.openWorkCount == 0)

        // A check-in or a status change recounts the work alone.
        let builds = viewModel.tableCacheBuildCount
        let workLoads = viewModel.workLoadCount
        second.statusRaw = WorkStatus.done.rawValue
        #expect(CoreDataTestHelpers.save(context))
        viewModel.refreshIfNeeded(viewContext: context, calendar: calendar, students: [ada, ben])
        #expect(viewModel.tableCacheBuildCount == builds)
        #expect(viewModel.workLoadCount == workLoads + 1)
        #expect(viewModel.signals(for: adaID).openWorkCount == 1)
    }
}

private extension StudentsRosterRedesignTests {
    /// Two open pieces of work for Ada (the second is returned) and a finished one for Ben.
    func seedWork(
        in context: NSManagedObjectContext, ada: UUID, ben: UUID, lesson: CDLesson
    ) throws -> CDWorkModel {
        let lessonID = try #require(lesson.id)
        func work(_ title: String, _ student: UUID, _ status: WorkStatus) -> CDWorkModel {
            let work = CoreDataTestHelpers.seedWorkModel(
                in: context, title: title, studentID: student, lessonID: lessonID
            )
            work.statusRaw = status.rawValue
            return work
        }
        _ = work("Clause cards", ada, .active)
        _ = work("Old", ben, .done)
        return work("Sentences", ada, .review)
    }
}
