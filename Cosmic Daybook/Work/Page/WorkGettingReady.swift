// WorkGettingReady.swift
// The Work page's "Getting ready" view (plan "Giving a lesson", step 6): a
// child's open practice and follow-up grouped under the lesson each leads
// to, soonest first, with the day it's due (the school day before that
// lesson) and On track or Behind. Work with no next lesson on a day goes
// last, under "Not on a day yet"; work at the end of a strand, or not from
// a lesson, under "Not leading to a lesson". Practice from a lesson she
// wasn't ready for leads to that lesson, when it's planned again for her.

import CoreData
import Foundation

struct WorkGettingReady {

    /// One lesson and the work due before it.
    struct Group: Identifiable {
        var id: String { lessonName + (day.map { "\($0.timeIntervalSince1970)" } ?? "") }
        /// The lesson it leads to; "Not leading to a lesson" for none.
        let lessonName: String
        /// The day she has it, when it's on one.
        let day: Date?
        /// The school day the work is due.
        let due: Date?
        var items: [ChildrenWorkBoard.Item]

        /// Behind once the due day has come.
        func isBehind(today: Date) -> Bool { due.map { AppCalendar.startOfDay(today) >= $0 } ?? false }
    }

    static let noLesson = "Not leading to a lesson"

    /// The groups for one child's items (practice and follow-up only).
    @MainActor
    static func groups(
        _ items: [ChildrenWorkBoard.Item], childID: UUID, lessons: [CDLesson], today: Date = Date(),
        context: NSManagedObjectContext
    ) -> [Group] {
        let sequences = WorkToShowFirst.Sequences(lessons: lessons)
        let byID = Dictionary(lessons.compactMap { lesson in lesson.id.map { ($0.uuidString, lesson) } },
                              uniquingKeysWith: { first, _ in first })
        let start = AppCalendar.startOfDay(today)
        var groups: [String: Group] = [:]
        for item in items where item.group == .afterLessons {
            let lesson = byID[item.work.lessonID.uppercased()] ?? byID[item.work.lessonID]
            let next = lesson.flatMap { LessonOrder.next(after: $0, in: lessons) }
            let later = PracticeCheckInTiming.nextPlannedLessonDays(
                after: item.work.lessonID, from: start, for: [childID], sequences: sequences, in: context
            )[childID]
            let day = NeededFirstWatch.lessonDay(
                after: item.work.lessonID, for: childID, from: start, sequences: sequences, in: context
            )
            // The same lesson planned again for her (she wasn't ready) comes first.
            let name = (day != nil && day != later ? lesson?.name : next?.name) ?? noLesson
            let key = name + (day.map { "\($0.timeIntervalSince1970)" } ?? "")
            let due = day.map { PracticeCheckInTiming.schoolDay(before: $0, in: context) }
            groups[key, default: Group(lessonName: name, day: day, due: due, items: [])].items.append(item)
        }
        return groups.values.sorted { lhs, rhs in
            switch (lhs.day, rhs.day) {
            case let (left?, right?): left == right ? lhs.lessonName < rhs.lessonName : left < right
            case (.some, .none): true
            case (.none, .some): false
            case (.none, .none): rhs.lessonName == noLesson && lhs.lessonName != noLesson
            }
        }
    }
}
