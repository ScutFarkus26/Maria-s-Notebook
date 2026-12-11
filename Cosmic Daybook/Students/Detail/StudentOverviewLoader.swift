// StudentOverviewLoader.swift
// Reads what the Overview tab says about one child (`StudentOverviewSummary`)
// from the store, hers only: her given lessons of the last year, her notes
// and the class's of the last year, and this month's attendance.

import CoreData
import Foundation

@MainActor
enum StudentOverviewLoader {

    /// What the page has read already (`StudentDetailViewModel`): her next
    /// lesson, her plans not yet given and their lessons.
    struct PlanReads {
        var upNext: StudentUpNext.NextLesson?
        var openPlans: [LessonAssignmentSnapshot] = []
        var plannedLessons: [UUID: CDLesson] = [:]
        /// False in the Sample Class, which offers no Not ready.
        var readsUpNext = true
    }

    /// The Overview for `student` as of `now`.
    static func load(
        student: CDStudent,
        plans: PlanReads,
        in context: NSManagedObjectContext,
        now: Date = Date(),
        calendar: Calendar = AppCalendar.shared
    ) -> StudentOverviewSummary {
        let upNext = plans.upNext
        let openPlans = plans.openPlans
        let plannedLessons = plans.plannedLessons
        let readsUpNext = plans.readsUpNext
        guard let studentID = student.id else { return StudentOverviewSummary() }
        let today = calendar.startOfDay(for: now)
        let yearAgo = calendar.date(byAdding: .year, value: -1, to: today) ?? today

        let given = givenLessons(of: studentID, since: yearAgo, in: context)
        var lessonIDs = Set(given.map(\.lessonID))
        if let upNext { lessonIDs.insert(upNext.lessonID) }
        let lessons = DataQueryService(context: context).fetchLessons(ids: lessonIDs)
            .merging(plannedLessons) { found, _ in found }
        let counted = given.filter { row in
            guard let lesson = lessons[row.lessonID] else { return true }
            return !DaysSinceLastLesson.isParsha(area: lesson.area, sequence: lesson.sequence)
        }

        var summary = StudentOverviewSummary()
        summary.lastLesson = lastLesson(of: studentID, among: counted, lessons: lessons, in: context)
        summary.upNext = upNext.map {
            upNextLesson($0, openPlans: openPlans, readsUpNext: readsUpNext, today: today, calendar: calendar)
        }

        // Plans from today on; one left on a past day isn't "next".
        var planned: [(libraryArea: String, date: Date)] = openPlans.compactMap { plan in
            guard let day = plan.scheduledFor, day >= today, let lesson = plannedLessons[plan.lessonID] else {
                return nil
            }
            return (lesson.area, day)
        }
        if let upNext, let day = upNext.upNextDay ?? upNext.scheduledFor, let lesson = lessons[upNext.lessonID] {
            planned.append((lesson.area, day))
        }
        let schoolCalendar = SchoolCalendarService.shared
        summary.areas = StudentAreaStrip.tiles(
            given: counted.compactMap { row in lessons[row.lessonID].map { ($0.area, row.date) } },
            planned: planned,
            schoolDaysSince: { schoolCalendar.schoolDaysBetween(start: $0, end: today, using: context) }
        )

        return refreshingNotesAndAttendance(summary, student: student, in: context, now: now, calendar: calendar)
    }

    /// `summary` with only the parts a note or an attendance mark moves read
    /// again (the latest observation, the month's attendance and today's
    /// mark): the page's answer to a note or attendance change, which used to
    /// read everything, the class's Up next line included.
    static func refreshingNotesAndAttendance(
        _ summary: StudentOverviewSummary,
        student: CDStudent,
        in context: NSManagedObjectContext,
        now: Date = Date(),
        calendar: Calendar = AppCalendar.shared
    ) -> StudentOverviewSummary {
        guard let studentID = student.id else { return summary }
        let today = calendar.startOfDay(for: now)
        let yearAgo = calendar.date(byAdding: .year, value: -1, to: today) ?? today
        var summary = summary
        summary.observation = StudentLatestObservation.latest(
            among: notes(about: studentID, since: yearAgo, in: context), about: studentID
        )
        (summary.attendance, summary.todayStatus) = attendance(
            of: student, studentID: studentID, today: today, in: context, calendar: calendar
        )
        return summary
    }

    // MARK: - Given lessons

    /// One lesson she was given.
    struct Given {
        let lessonID: UUID
        let date: Date
        /// The presentation, when it is one (not a history row alone).
        let presentation: CDLessonAssignment?
        let presentationID: UUID?
        let state: LessonPresentationState?
    }

    /// Her given lessons since `cutoff`, by the record's rule ("given" is a
    /// presented presentation naming her, or a history row with the day she
    /// had it; `DaysSinceLastLesson.lastLessons`): her presentations read
    /// through `StudentAssignmentsFetch`, her history rows by her id.
    static func givenLessons(of studentID: UUID, since cutoff: Date, in context: NSManagedObjectContext) -> [Given] {
        let presented = StudentAssignmentsFetch.assignments(
            of: studentID, matching: DaysSinceLastLesson.presentedInWindowPredicate(since: cutoff), in: context
        )
        let historyRequest = CDFetchRequest(CDLessonPresentation.self)
        historyRequest.predicate = NSPredicate(
            format: "studentID CONTAINS[c] %@ AND presentedAt >= %@", studentID.uuidString, cutoff as CVarArg
        )
        let history = context.safeFetch(historyRequest).filter {
            !$0.isDeleted && UUID(uuidString: $0.studentID.trimmed()) == studentID
        }
        var stateByLesson: [UUID: LessonPresentationState] = [:]
        for row in history.sorted(by: { ($0.presentedAt ?? .distantPast) < ($1.presentedAt ?? .distantPast) }) {
            if let lessonID = UUID(uuidString: row.lessonID) { stateByLesson[lessonID] = row.state }
        }

        var rows: [Given] = []
        var seenPresentations = Set<UUID>()
        for assignment in presented {
            guard let lessonID = assignment.lessonIDUUID,
                  let date = DaysSinceLastLesson.givenDate(
                    presentedAt: assignment.presentedAt, scheduledFor: assignment.scheduledFor
                  ) else { continue }
            if let id = assignment.id { seenPresentations.insert(id) }
            rows.append(Given(
                lessonID: lessonID, date: date, presentation: assignment, presentationID: assignment.id,
                state: stateByLesson[lessonID]
            ))
        }
        for row in history {
            let presentationID = row.presentationID.flatMap { UUID(uuidString: $0) }
            guard let lessonID = UUID(uuidString: row.lessonID), let date = row.presentedAt,
                  presentationID.map({ !seenPresentations.contains($0) }) ?? true else { continue }
            rows.append(Given(
                lessonID: lessonID, date: date, presentation: nil, presentationID: presentationID,
                state: stateByLesson[lessonID]
            ))
        }
        return rows
    }

    private static func lastLesson(
        of studentID: UUID, among given: [Given], lessons: [UUID: CDLesson], in context: NSManagedObjectContext
    ) -> StudentOverviewSummary.LastLesson? {
        guard let last = given.max(by: { $0.date < $1.date }) else { return nil }
        let presentation = last.presentation ?? last.presentationID.flatMap { id in
            context.safeFetchFirst(fetchPresentation(id))
        }
        let others = Set(presentation?.resolvedStudentIDs ?? []).subtracting([studentID])
        let classmates = DataQueryService(context: context).fetchStudents(ids: others)
            .map(\.shortName)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let lesson = lessons[last.lessonID]
        return StudentOverviewSummary.LastLesson(
            lessonName: lesson?.name ?? presentation?.lessonTitleSnapshot ?? "A lesson",
            area: lesson?.area.trimmed() ?? "",
            date: last.date,
            classmates: classmates,
            standing: StudentOverviewWords.standing(last.state)
        )
    }

    private static func fetchPresentation(_ id: UUID) -> NSFetchRequest<CDLessonAssignment> {
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
        request.fetchLimit = 1
        return request
    }

    // MARK: - Up next

    private static func upNextLesson(
        _ next: StudentUpNext.NextLesson, openPlans: [LessonAssignmentSnapshot],
        readsUpNext: Bool, today: Date, calendar: Calendar
    ) -> StudentOverviewSummary.UpNextLesson {
        // Her plan for it: the one on the day it is planned for, else any.
        let plans = openPlans.filter { $0.lessonID == next.lessonID }
        let plan = plans.first { $0.scheduledFor == next.scheduledFor } ?? plans.first
        // A time the guide set; an ordering slot (morning/afternoon) is no time.
        let time = DayHalfPlanner.keptTime(of: next.scheduledFor, using: calendar)
        return StudentOverviewSummary.UpNextLesson(
            lessonID: next.lessonID,
            lessonName: next.lessonName,
            subject: next.subject,
            day: next.upNextDay ?? next.scheduledFor,
            time: time,
            groupSize: plan.map(\.studentIDs.count),
            isTodaysPick: readsUpNext && next.upNextDay.map { calendar.isDate($0, inSameDayAs: today) } == true
        )
    }

    // MARK: - Notes

    /// Her notes and the class's (context notes aside) written since `cutoff`.
    private static func notes(
        about studentID: UUID, since cutoff: Date, in context: NSManagedObjectContext
    ) -> [CDNote] {
        let request = CDFetchRequest(CDNote.self)
        request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            CDNote.aboutPredicate(studentID, .withClass),
            NSPredicate(format: "createdAt >= %@", cutoff as CVarArg)
        ])
        request.fetchBatchSize = 100
        return context.safeFetch(request)
    }

    // MARK: - Attendance

    private static func attendance(
        of student: CDStudent, studentID: UUID, today: Date,
        in context: NSManagedObjectContext, calendar: Calendar
    ) -> (StudentOverviewSummary.AttendanceMonth, AttendanceStatus?) {
        let monthStart = calendar.dateInterval(of: .month, for: today)?.start ?? today
        let tomorrow = AppCalendar.dayStart(after: today, calendar: calendar)
        let request = CDFetchRequest(CDAttendanceRecord.self)
        request.predicate = NSPredicate(
            format: "studentID == %@ AND date >= %@ AND date < %@",
            studentID.uuidString, monthStart as CVarArg, tomorrow as CVarArg
        )
        let records = context.safeFetch(request).deduplicatedPerStudentDay()
        // From her first day when she started this month.
        let started = student.dateStarted.map { calendar.startOfDay(for: $0) } ?? monthStart
        let from = max(monthStart, started)
        let schoolCalendar = SchoolCalendarService.shared
        let month = StudentAttendanceMonth.summary(
            records: records,
            schoolDaysBeforeToday: schoolCalendar.schoolDaysBetween(start: from, end: today, using: context),
            todayIsSchoolDay: !schoolCalendar.isNonSchoolDaySync(today, using: context),
            today: today,
            calendar: calendar
        )
        let todayRecord = records.first { $0.date.map { calendar.isDate($0, inSameDayAs: today) } == true }
        let todayStatus = todayRecord.map(\.status).flatMap { $0 == .unmarked ? nil : $0 }
        return (month, todayStatus)
    }
}
