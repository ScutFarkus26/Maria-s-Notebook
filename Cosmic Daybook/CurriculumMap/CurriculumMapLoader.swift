// CurriculumMapLoader.swift
// Reduces the notebook's records to the Sendable refs the engine reads. Runs
// inside `perform` on a background context — the whole snapshot is a handful
// of table scans, which is small at 22 children and a few hundred lessons but
// not something the main actor should do on every sync tick.
//
// Cross-store by design: lessons, presentations and mastery live in the
// shared store, work, practice and recall checks in the private one. They
// join in memory on string ids, as every other screen in the app joins them.

import CoreData
import Foundation

nonisolated enum CurriculumMapLoader {

    /// Call inside `context.perform` on a private-queue context.
    static func snapshot(in context: NSManagedObjectContext) -> CurriculumMapInput {
        var input = CurriculumMapInput()
        input.lessons = lessons(in: context)
        input.students = students(in: context)
        input.presentations = presentations(in: context)
        input.masteries = masteries(in: context)
        input.work = work(in: context)
        input.practice = practice(in: context)
        input.recalls = recalls(in: context)
        input.strandPlaces = StrandService.allPlaces(in: context)
        return input
    }

    /// One child's snapshot: every lesson, and only her records, for a screen
    /// about her alone (the Learning tab). `ClassGridEngine.cells(for:input:)`
    /// over it gives the cells the classroom snapshot gives her. The roster of
    /// a presentation is an encoded list, so the given presentations' rosters
    /// are read as one column and only hers come back as objects
    /// (`StudentAssignmentsFetch`); her work brings the rows beside it that
    /// tell a classmate's copy from a row she shares
    /// (`WorkOwnership.Reader(covering:in:)`). Call inside `context.perform`.
    static func snapshot(forStudent studentID: UUID, in context: NSManagedObjectContext) -> CurriculumMapInput {
        let key = studentID.uuidString
        var input = CurriculumMapInput()
        input.lessons = lessons(in: context)
        input.students = students(matching: NSPredicate(format: "id == %@", studentID as CVarArg), in: context)
        input.presentations = presentations(
            StudentAssignmentsFetch.assignments(
                of: studentID, matching: givenPredicate, in: context
            )
        )
        input.masteries = masteries(matching: NSPredicate(format: "studentID ==[c] %@", key), in: context)
        let request = workRequest()
        request.predicate = NSPredicate(format: "studentID ==[c] %@ OR ANY participants.studentID ==[c] %@", key, key)
        let rows = context.safeFetch(request)
        input.work = workRefs(rows, ownership: WorkOwnership.Reader(covering: rows, in: context))
        var ownerByWork: [String: UUID] = [:]
        for row in rows {
            guard let id = row.id?.uuidString, let owner = UUID(uuidString: row.studentID) else { continue }
            ownerByWork[id] = owner
        }
        input.practice = practice(onWork: ownerByWork, in: context)
        input.recalls = recalls(matching: NSPredicate(format: "studentID ==[c] %@", key), in: context)
        input.strandPlaces = StrandService.allPlaces(in: context)
        return input
    }

    // MARK: - Tables

    /// The lessons a child can be given: a note for the guide
    /// (`isTeacherNote`) is on no grid, map or count.
    private static func lessons(in context: NSManagedObjectContext) -> [CurriculumLessonRef] {
        let request = CDFetchRequest(CDLesson.self)
        request.predicate = CDLesson.givablePredicate
        request.fetchBatchSize = 200
        let fetched: [CDLesson] = context.safeFetch(request)
        return fetched.compactMap(lessonRef)
    }

    private static func lessonRef(_ lesson: CDLesson) -> CurriculumLessonRef? {
        guard let id: UUID = lesson.id else { return nil }
        let greatLessonRaw: String? = lesson.greatLessonRaw
        let taggedGreatLesson: String? = (greatLessonRaw?.isEmpty ?? true) ? nil : greatLessonRaw
        let isStory: Bool = lesson.lessonFormatRaw == LessonFormat.story.rawValue
        return CurriculumLessonRef(
            id: id,
            name: lesson.name,
            area: lesson.area.trimmed(),
            sequence: lesson.sequence.trimmed(),
            section: lesson.section.trimmed(),
            orderInSequence: Int(lesson.orderInSequence),
            sortIndex: Int(lesson.sortIndex),
            greatLessonRaw: taggedGreatLesson,
            isStory: isStory,
            isKeyLesson: lesson.isKeyLesson
        )
    }

    private static func students(
        matching predicate: NSPredicate? = nil, in context: NSManagedObjectContext
    ) -> [CurriculumStudentRef] {
        let request = CDFetchRequest(CDStudent.self)
        request.predicate = predicate
        return context.safeFetch(request).compactMap { student in
            guard let id = student.id else { return nil }
            return CurriculumStudentRef(
                id: id,
                firstName: student.firstName,
                lastName: student.lastName,
                nickname: student.nickname.flatMap { $0.trimmed().isEmpty ? nil : $0 },
                levelRaw: student.levelRaw,
                dateStarted: student.dateStarted,
                // In the class today (`hasLeft(by:)`): one leaving Friday
                // keeps her column until then (domain logic review R7).
                isEnrolled: !student.hasLeft(by: Date())
            )
        }
    }

    /// Given presentations only; a plan that was never given is not evidence.
    private static var givenPredicate: NSPredicate {
        NSPredicate(format: "stateRaw == %@", LessonAssignmentState.presented.rawValue)
    }

    private static func presentations(in context: NSManagedObjectContext) -> [CurriculumPresentationRef] {
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = givenPredicate
        request.fetchBatchSize = 200
        return presentations(context.safeFetch(request))
    }

    private static func presentations(_ assignments: [CDLessonAssignment]) -> [CurriculumPresentationRef] {
        assignments.compactMap { assignment in
            guard let id = assignment.id, let lessonID = assignment.lessonIDUUID else { return nil }
            return CurriculumPresentationRef(
                id: id,
                lessonID: lessonID,
                studentIDs: assignment.resolvedStudentIDs,
                presentedAt: assignment.presentedAt,
                confirmedStudentIDs: assignment.confirmedStudentIDs.compactMap(UUID.init(uuidString:))
            )
        }
    }

    private static func masteries(
        matching predicate: NSPredicate? = nil, in context: NSManagedObjectContext
    ) -> [CurriculumMasteryRef] {
        let request = CDFetchRequest(CDLessonPresentation.self)
        request.predicate = predicate
        request.fetchBatchSize = 200
        return context.safeFetch(request).compactMap { record in
            guard let id = record.id,
                  let studentID = UUID(uuidString: record.studentID),
                  let lessonID = UUID(uuidString: record.lessonID) else { return nil }
            // The one mastery rule (`SequenceStanding.isMasteryMark`, what
            // `MasteryMarking.isMastered` reads), and the state the guide
            // stored by hand, which holds the ladder's floor.
            return CurriculumMasteryRef(
                id: id,
                studentID: studentID,
                lessonID: lessonID,
                isMastered: SequenceStanding.isMasteryMark(record),
                presentedAt: record.presentedAt,
                masteredAt: record.masteredAt,
                lastObservedAt: record.lastObservedAt,
                storedState: record.floorState
            )
        }
    }

    /// Every work row, with its participants. Each row reads `participants`
    /// below, so they are prefetched: one `IN` query per batch of rows instead
    /// of a to-many fault — one SELECT — per row.
    static func workRequest() -> NSFetchRequest<CDWorkModel> {
        let request = CDFetchRequest(CDWorkModel.self)
        request.fetchBatchSize = 200
        request.relationshipKeyPathsForPrefetching = ["participants"]
        return request
    }

    private static func work(in context: NSManagedObjectContext) -> [CurriculumWorkRef] {
        let rows = context.safeFetch(workRequest())
        return workRefs(rows, ownership: WorkOwnership.Reader(rows: rows))
    }

    /// Whose each row is: the one ownership rule's two facts about a row,
    /// read here so the engine can apply it to the snapshot
    /// (`WorkOwnership.work(of:among:)`).
    private static func workRefs(_ rows: [CDWorkModel], ownership: WorkOwnership.Reader) -> [CurriculumWorkRef] {
        rows.compactMap { work in
            guard let id = work.id, let lessonID = UUID(uuidString: work.lessonID) else { return nil }
            let participants = (work.participants?.allObjects as? [CDWorkParticipantEntity]) ?? []
            var studentIDs: [UUID] = participants.compactMap { UUID(uuidString: $0.studentID) }
            let owner = UUID(uuidString: work.studentID)
            if let owner, !studentIDs.contains(owner) {
                studentIDs.insert(owner, at: 0)
            }
            return CurriculumWorkRef(
                id: id,
                lessonID: lessonID,
                studentIDs: studentIDs,
                statusRaw: work.statusRaw,
                assignedAt: work.assignedAt ?? work.createdAt,
                completedAt: work.completedAt,
                lastTouchedAt: work.lastTouchedAt,
                ownerID: owner,
                isSharedRow: studentIDs.count > 1 && ownership.isShared(work),
                assignmentKey: ownership.assignment(of: work)
            )
        }
    }

    /// Practice is a check-in (`CDWorkCheckIn.isPractice`), on one child's work.
    private static func practice(in context: NSManagedObjectContext) -> [CurriculumPracticeRef] {
        let request = CDFetchRequest(CDWorkCheckIn.self)
        request.predicate = CDWorkCheckIn.practicePredicate
        request.fetchBatchSize = 200
        return context.safeFetch(request).compactMap { checkIn in
            guard let id = checkIn.id, let workID = UUID(uuidString: checkIn.workID) else { return nil }
            let owner = checkIn.resolvedWork(in: context).flatMap { UUID(uuidString: $0.studentID) }
            return CurriculumPracticeRef(
                id: id,
                date: checkIn.date,
                studentIDs: owner.map { [$0] } ?? [],
                workIDs: [workID]
            )
        }
    }

    /// Practice on the rows in `ownerByWork` (work id → its owner), counted
    /// for the owner as `practice(in:)` counts it, without a fetch per row.
    private static func practice(
        onWork ownerByWork: [String: UUID], in context: NSManagedObjectContext
    ) -> [CurriculumPracticeRef] {
        guard !ownerByWork.isEmpty else { return [] }
        let request = CDFetchRequest(CDWorkCheckIn.self)
        request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            CDWorkCheckIn.practicePredicate,
            NSPredicate(format: "workID IN[c] %@", Array(ownerByWork.keys))
        ])
        return context.safeFetch(request).compactMap { checkIn in
            guard let id = checkIn.id, let workID = UUID(uuidString: checkIn.workID) else { return nil }
            let owner = ownerByWork[workID.uuidString]
            return CurriculumPracticeRef(
                id: id,
                date: checkIn.date,
                studentIDs: owner.map { [$0] } ?? [],
                workIDs: [workID]
            )
        }
    }

    private static func recalls(
        matching predicate: NSPredicate? = nil, in context: NSManagedObjectContext
    ) -> [CurriculumRecallRef] {
        let request = CDFetchRequest(CDLessonRecallCheck.self)
        request.predicate = predicate
        request.fetchBatchSize = 200
        return context.safeFetch(request).compactMap { check in
            guard let id = check.id,
                  let studentID = UUID(uuidString: check.studentID),
                  let lessonID = UUID(uuidString: check.lessonID) else { return nil }
            return CurriculumRecallRef(
                id: id,
                studentID: studentID,
                lessonID: lessonID,
                outcome: check.outcome,
                checkedAt: check.checkedAt
            )
        }
    }

    // MARK: - Change Detection

    /// Entities whose saves change what the grids show. Notes are deliberately
    /// absent: an observation attaches to a presentation but does not move a cell.
    static let watchedEntityNames: Set<String> = [
        "Lesson", "Student", "LessonAssignment", "LessonPresentation",
        "WorkModel", "WorkParticipantEntity", "WorkCheckIn", "LessonRecallCheck"
    ]
}
