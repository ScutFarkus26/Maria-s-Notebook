// TodayViewModel+CheckFirst.swift
// "Look first: Bead Frame practice" beside each child on Today's lesson rows
// (plan "One lesson list on Today"; before it, one "Still practicing" line per
// row): the children on a lesson not yet given who still have work open on
// an earlier lesson in its sequence (`WorkToShowFirst`), so the guide sees it
// before she gives the next one. One read for the whole day's lessons.
//
// Each line carries its work rows (plan "Lessons essentials", step 3), so the
// row can settle it in one tap (Still going / Done / Mastered) and the Given
// sheet can list it under the child.

import CoreData
import Foundation

/// One child's earlier work to look at before a lesson.
struct TodayCheckFirst: Equatable {
    /// "Check first: Bead Frame practice"
    let line: String
    let practice: [UpNextEarlierPractice]
}

extension TodayViewModel {

    /// child → line for `assignment`; empty when nobody has anything open.
    func checkFirst(for assignment: CDLessonAssignment) -> [UUID: String] {
        (assignment.id.flatMap { checkFirstLines[$0] } ?? [:]).mapValues(\.line)
    }

    /// child → her earlier open work for `assignment`.
    func earlierPractice(for assignment: CDLessonAssignment) -> [UUID: [UpNextEarlierPractice]] {
        (assignment.id.flatMap { checkFirstLines[$0] } ?? [:]).mapValues(\.practice)
    }

    /// Each pending lesson's lines, keyed by presentation id, then child; a
    /// lesson with nobody to check is absent. Nothing is read without the
    /// library (the view hands it in on appear).
    static func checkFirstLines(
        for assignments: [CDLessonAssignment],
        lessons: [CDLesson]?,
        in context: NSManagedObjectContext
    ) -> [UUID: [UUID: TodayCheckFirst]] {
        guard let lessons, !lessons.isEmpty else { return [:] }
        var requests: [UUID: WorkToShowFirst.Request] = [:]
        for assignment in assignments where !assignment.isPresented {
            guard let id = assignment.id else { continue }
            let children = Set(assignment.resolvedStudentIDs)
            guard !children.isEmpty else { continue }
            requests[id] = WorkToShowFirst.Request(
                lessonID: assignment.resolvedLessonID.uuidString, studentIDs: children
            )
        }
        guard !requests.isEmpty else { return [:] }
        let found = WorkToShowFirst.find(requests, sequences: WorkToShowFirst.Sequences(lessons: lessons), in: context)
        return found.compactMapValues { byChild in
            let lines = byChild.compactMapValues { items -> TodayCheckFirst? in
                guard let line = WorkToShowFirst.checkFirstLine(items) else { return nil }
                return TodayCheckFirst(line: line, practice: items.map {
                    UpNextEarlierPractice(workObjectID: $0.work.objectID, title: $0.workTitle ?? $0.lessonName)
                })
            }
            return lines.isEmpty ? nil : lines
        }
    }
}
