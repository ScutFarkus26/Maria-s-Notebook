//
//  InboxPlacement+CheckFirst.swift
//  Cosmic Daybook
//
//  "Check first" on the Inbox (domain logic review A6). A lesson can list
//  prerequisites from other sequences; one a child hasn't been given holds her
//  at "Ready, check first" in the ready queue, Today, Groups, Claude and the
//  Checklist (`ReadyForNextEngine.PrerequisiteRecord`). The Inbox reads the
//  same record and shows the same tag on the line. It is a reason to look,
//  never a lock: Ready and Brewing stay as the lesson before decides them.
//

import CoreData
import Foundation

extension InboxPlacement {

    /// Inbox row id → child → what to check first ("Equivalent Figures not
    /// yet presented"), in the lesson's order. Only rows with something.
    typealias CheckFirst = [UUID: [UUID: [String]]]

    /// The prerequisites each child on `inboxRows` hasn't been given, read
    /// once over the rows' lessons. Rows whose lessons list none cost nothing
    /// past the scan.
    static func checkFirst(
        inboxRows: [CDLessonAssignment],
        lessons: [CDLesson],
        in context: NSManagedObjectContext
    ) -> CheckFirst {
        let rowLessonIDs = Set(inboxRows.compactMap { UUID(uuidString: $0.lessonID) })
        let rowLessons = lessons.filter { lesson in lesson.id.map(rowLessonIDs.contains) ?? false }
        guard rowLessons.contains(where: { !$0.prerequisiteLessonUUIDs.isEmpty }) else { return [:] }
        let students = Set(inboxRows.flatMap(\.resolvedStudentIDs).map(\.uuidString))
        let record = ReadyForNextEngine.PrerequisiteRecord(lessons: rowLessons, students: students, in: context)
        var result: CheckFirst = [:]
        for row in inboxRows {
            guard let rowID = row.id, let lessonID = UUID(uuidString: row.lessonID)?.uuidString else { continue }
            var byChild: [UUID: [String]] = [:]
            for child in row.resolvedStudentIDs {
                let reasons = record.reasons(lesson: lessonID, student: child.uuidString)
                if !reasons.isEmpty { byChild[child] = reasons }
            }
            if !byChild.isEmpty { result[rowID] = byChild }
        }
        return result
    }

    /// `results` with each row's things to check first on it
    /// (`BlockingCheckResult.checkFirstReasons`), for the judged children
    /// (enrolled and shown) whom the lesson before doesn't hold back: a child
    /// not ready yet stays not ready, as `ReadinessVerdict.checkingFirst`
    /// keeps her. Nothing here moves a row between Ready and Brewing.
    static func addingCheckFirst(
        _ checkFirst: CheckFirst, to results: Results, judgedStudentIDs: Set<UUID>
    ) -> Results {
        var results = results
        for (rowID, byChild) in checkFirst {
            guard var result = results[rowID] else { continue }
            let readiness = result.perStudentReadiness
            result.checkFirstReasons = byChild.filter { child, _ in
                judgedStudentIDs.contains(child) && (readiness[child]?.isReady ?? true)
            }
            results[rowID] = result
        }
        return results
    }

    /// `base` (the Inbox's other readiness inputs) with `checkFirst` folded
    /// in, so a prerequisite given elsewhere redraws the tag.
    static func readinessHash(_ base: Int, checkFirst: CheckFirst) -> Int {
        var hasher = Hasher()
        hasher.combine(base)
        for (rowID, byChild) in checkFirst.sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
            hasher.combine(rowID)
            for (child, reasons) in byChild.sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
                hasher.combine(child)
                hasher.combine(reasons)
            }
        }
        return hasher.finalize()
    }
}
