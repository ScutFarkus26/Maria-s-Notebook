// StudentUpNext.swift
// One answer to "what is her next lesson?" (students essentials 2026-12-03,
// item 2), for the roster's Up next column, the student page and Claude's
// student_record.
//
// The Up next line's pick comes first: today's, on a school day, or the
// first day of the week's preview that names her (the line writes only
// today's picks to the calendar; the rest of the week is computed, so a
// calendar-only answer would be blank most days). The line already counts
// the Inbox plans that mark a lesson ready. With no pick (an adolescent, a
// subject with no strand, a day off, the Sample Class) the answer is her
// earliest planned presentation not yet given, as the roster read before.
//
// Batch-first: one Up next run and one fetch of planned presentations serve
// every child asked about, and one fetch reads their lessons.

import CoreData
import Foundation

enum StudentUpNext {

    /// A child's next lesson.
    struct NextLesson: Equatable, Sendable {
        let studentID: UUID
        let lessonID: UUID
        let lessonName: String
        /// The lesson's subject: the Up next subject ("Math", "Geography")
        /// for a pick, else the lesson's area.
        let subject: String
        /// The planned presentation's day and time when it is on the calendar.
        let scheduledFor: Date?
        /// The day the Up next line has it (today, or a preview day); nil when
        /// the answer is a plan the line didn't pick.
        let upNextDay: Date?

        var isUpNextPick: Bool { upNextDay != nil }
    }

    /// One child's place in the Up next line, read from the engine's result.
    struct LinePick: Equatable, Sendable {
        let lessonID: String
        let subject: String
        let day: Date
        /// The plan on the calendar for it, when there is one (today's).
        let planID: String?
    }

    /// Every child in `studentIDs` with a next lesson: the line's pick, else
    /// her earliest planned presentation not yet given. `readsUpNext` false
    /// (the Sample Class: the line's marks are app-wide) skips the line.
    static func nextLessons(
        for studentIDs: Set<UUID>,
        in context: NSManagedObjectContext,
        today: Date = Date(),
        readsUpNext: Bool = true,
        ledger: UpNextLedger? = nil,
        settings: UpNextSettings = UpNextSettingsStore.current,
        calendar: Calendar = AppCalendar.shared
    ) -> [UUID: NextLesson] {
        guard !studentIDs.isEmpty else { return [:] }
        var line: [String: LinePick] = [:]
        if readsUpNext {
            let plan = linePlan(in: context, today: today, ledger: ledger, settings: settings, calendar: calendar)
            let wanted = Set(studentIDs.map(\.uuidString))
            if plan.isSchoolDay, !plan.childIDs.isDisjoint(with: wanted) { line = plan.line }
        }
        let planned = earliestPlans(for: studentIDs, in: context)
        var plansByID: [String: CDLessonAssignment] = [:]
        for plan in planned.values {
            if let id = plan.id?.uuidString { plansByID[id] = plan }
        }

        var answers: [UUID: Answer] = [:]
        for studentID in studentIDs {
            if let pick = line[studentID.uuidString], let lessonID = UUID(uuidString: pick.lessonID) {
                let plan = pick.planID.flatMap { plansByID[$0] ?? fetchPlan(id: $0, in: context) }
                answers[studentID] = Answer(
                    lessonID: lessonID, subject: pick.subject, scheduledFor: plan?.scheduledFor, upNextDay: pick.day
                )
            } else if let plan = planned[studentID], let lessonID = plan.lessonIDUUID {
                answers[studentID] = Answer(
                    lessonID: lessonID, subject: nil, scheduledFor: plan.scheduledFor, upNextDay: nil
                )
            }
        }

        let lessons = DataQueryService(context: context).fetchLessons(ids: Set(answers.values.map(\.lessonID)))
        var result: [UUID: NextLesson] = [:]
        for (studentID, answer) in answers {
            guard let lesson = lessons[answer.lessonID] else { continue }
            result[studentID] = NextLesson(
                studentID: studentID, lessonID: answer.lessonID, lessonName: lesson.name,
                subject: answer.subject ?? lesson.area, scheduledFor: answer.scheduledFor,
                upNextDay: answer.upNextDay
            )
        }
        return result
    }

    /// The whole roster's place in the line. The app's own ledger (`ledger`
    /// nil) shares one plan per context (`StudentUpNextCache`); a ledger passed
    /// in (tests, the Sample Class) is read fresh every time.
    private static func linePlan(
        in context: NSManagedObjectContext, today: Date, ledger: UpNextLedger?, settings: UpNextSettings,
        calendar: Calendar
    ) -> StudentUpNextCache.Plan {
        func compute() -> StudentUpNextCache.Plan {
            let loaded = UpNextLoader(context: context, ledger: ledger ?? .synced, calendar: calendar)
                .load(today: today, settings: settings)
            let ids = Set(loaded.input.children.map(\.id))
            let line = loaded.isSchoolDay && !ids.isEmpty
                ? linePicks(in: UpNextEngine.plan(loaded.input), isSchoolDay: true) : [:]
            return StudentUpNextCache.Plan(childIDs: ids, isSchoolDay: loaded.isSchoolDay, line: line)
        }
        guard ledger == nil else { return compute() }
        return StudentUpNextCache.shared.plan(
            in: context, today: today, settings: settings, calendar: calendar, compute: compute
        )
    }

    /// A child's answer before her lesson is read.
    private struct Answer {
        let lessonID: UUID
        let subject: String?
        let scheduledFor: Date?
        let upNextDay: Date?
    }

    /// One child's next lesson (`nextLessons(for:)` for her alone).
    static func nextLesson(
        for studentID: UUID,
        in context: NSManagedObjectContext,
        today: Date = Date(),
        readsUpNext: Bool = true,
        ledger: UpNextLedger? = nil,
        settings: UpNextSettings = UpNextSettingsStore.current,
        calendar: Calendar = AppCalendar.shared
    ) -> NextLesson? {
        nextLessons(
            for: [studentID], in: context, today: today, readsUpNext: readsUpNext,
            ledger: ledger, settings: settings, calendar: calendar
        )[studentID]
    }

    /// Each child's first place in the line: today's pick not yet given
    /// (morning before afternoon), else the earliest preview day naming her.
    /// Nothing on a day without school, when the line plans nothing.
    static func linePicks(in result: UpNextResult, isSchoolDay: Bool) -> [String: LinePick] {
        guard isSchoolDay else { return [:] }
        var picks: [String: LinePick] = [:]
        func take(_ day: UpNextDay, skippingGiven: Bool) {
            let ordered = UpNextHalf.allCases.flatMap { day.picks(in: $0) }
            for pick in ordered where !(skippingGiven && pick.isGiven) {
                for child in pick.children where picks[child] == nil {
                    picks[child] = LinePick(
                        lessonID: pick.lessonID, subject: pick.subject.title, day: day.day, planID: pick.planID
                    )
                }
            }
        }
        take(result.today, skippingGiven: true)
        for day in result.preview.sorted(by: { $0.day < $1.day }) {
            take(day, skippingGiven: false)
        }
        return picks
    }

    // MARK: - Reads

    /// Each child's earliest planned presentation not yet given, from one
    /// fetch of the plans with a day.
    private static func earliestPlans(
        for studentIDs: Set<UUID>, in context: NSManagedObjectContext
    ) -> [UUID: CDLessonAssignment] {
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(
            format: "stateRaw == %@ AND scheduledFor != nil", LessonAssignmentState.scheduled.rawValue
        )
        request.sortDescriptors = [NSSortDescriptor(key: "scheduledFor", ascending: true)]
        var earliest: [UUID: CDLessonAssignment] = [:]
        for assignment in context.safeFetch(request) where assignment.lessonIDUUID != nil {
            for studentID in assignment.resolvedStudentIDs
            where studentIDs.contains(studentID) && earliest[studentID] == nil {
                earliest[studentID] = assignment
            }
            if earliest.count == studentIDs.count { break }
        }
        return earliest
    }

    private static func fetchPlan(id: String, in context: NSManagedObjectContext) -> CDLessonAssignment? {
        guard let uuid = UUID(uuidString: id) else { return nil }
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(format: "id == %@", uuid as CVarArg)
        request.fetchLimit = 1
        return context.safeFetchFirst(request)
    }
}
