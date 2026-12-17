//
//  MCPNotebookTools+ScheduleAway.swift
//  Cosmic Daybook
//
//  What schedule_presentation and reschedule_presentation add to their
//  replies about the plan's children who are with another teacher that day
//  (plan "Co-teacher times when scheduling", decision 8). It never refuses:
//  the guide may book over a flexible group on purpose.
//

import CoreData
import Foundation

extension MCPNotebookTools {

    /// " Lucy T is with Morah Devora 9:50–10:20." for a plan at a set time
    /// that overlaps a group; " Lucy T is away 9:50–10:20 that morning." for
    /// an untimed plan with a group in its half; "" otherwise.
    static func awaySuffix(for assignment: CDLessonAssignment, in modelContext: NSManagedObjectContext) -> String {
        guard let scheduled = assignment.scheduledFor else { return "" }
        let calendar = AppCalendar.shared
        let day = calendar.startOfDay(for: scheduled)
        guard let away = AwayTimes.days(from: day, through: day, in: modelContext, calendar: calendar)[day],
              !away.isEmpty else { return "" }
        let studentIDs = assignment.resolvedStudentIDs
        let children = AwayDay.keys(studentIDs)
        let lessonMinute: Int?
        let clashes: [AwayClash]
        switch DayHalfPlanner.moment(of: scheduled, using: calendar) {
        case .time(let moment):
            let minute = TimetableDay.minute(of: moment, calendar: calendar)
            lessonMinute = minute
            clashes = away.clashes(children: children, start: minute)
        case .half(let period):
            lessonMinute = nil
            clashes = away.away(children: children, in: period == .afternoon ? .afternoon : .morning)
        }
        var turnLine: String?
        if away.guideIsOut {
            turnLine = "You're out that day."
        } else if let minute = lessonMinute, let turn = away.turnClash(children: children, start: minute) {
            turnLine = AwayText.turnLine(turn) + "."
        }
        guard !clashes.isEmpty || turnLine != nil else { return "" }
        let students = (try? StudentRepository(context: modelContext).fetchStudents(ids: studentIDs)) ?? []
        let names = Dictionary(
            students.compactMap { student in student.id.map { ($0.uuidString.uppercased(), student.shortName) } },
            uniquingKeysWith: { first, _ in first }
        )
        let lines = AwayText.scheduledLines(clashes, lessonMinute: lessonMinute) { names[$0] }
        return " " + (lines + [turnLine].compactMap { $0 }).joined(separator: " ")
    }

    /// What schedule_presentation and reschedule_presentation add after
    /// their receipt: the children away then (`awaySuffix`), then any child
    /// with two lessons in the plan's half of the day (`twoInHalfSuffix`).
    static func scheduleWarnings(
        for assignment: CDLessonAssignment, in modelContext: NSManagedObjectContext
    ) -> String {
        awaySuffix(for: assignment, in: modelContext) + twoInHalfSuffix(for: assignment, in: modelContext)
    }

    /// " Simma Z has two lessons this morning: The Concept of a Multiple at
    /// 9:45 and Subtraction at 10:45." for each of the plan's children who now
    /// has two or more of the guide's lessons in its half of the day; ""
    /// otherwise. A warning, never a refusal: Danny may want two on purpose,
    /// and an Up next exception that allows two that half quiets it.
    static func twoInHalfSuffix(
        for assignment: CDLessonAssignment, in modelContext: NSManagedObjectContext
    ) -> String {
        guard let id = assignment.id, let scheduled = assignment.scheduledFor else { return "" }
        let calendar = AppCalendar.shared
        let day = calendar.startOfDay(for: scheduled)
        let warnings = ScheduleDayResolver.twoInHalfWarnings(
            ScheduleLessonPlan.lessons(on: day, in: modelContext, calendar: calendar),
            mayDoubleUp: ScheduleDoubleUps.allowed(
                ScheduleDoubleUps.exceptions(in: modelContext), on: day, calendar: calendar
            ),
            wholeClass: ScheduleLessonPlan.classLine(in: modelContext)
        ).filter { warning in
            guard case let .childTwoInHalf(_, _, lessons) = warning else { return false }
            return lessons.contains { $0.id == id }
        }
        guard !warnings.isEmpty else { return "" }
        let ids = assignment.resolvedStudentIDs
        let students = (try? StudentRepository(context: modelContext).fetchStudents(ids: ids)) ?? []
        let names = AwayOnCards.names(students)
        return " " + warnings.map { $0.text(name: { names[$0.uppercased()] }) }.joined(separator: " ")
    }
}
