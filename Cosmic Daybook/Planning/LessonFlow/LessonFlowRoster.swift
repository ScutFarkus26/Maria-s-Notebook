// LessonFlowRoster.swift
// Adding and removing children on the lesson sheet (Danny, 2026-12-16: "I
// should be able to add/remove people from this screen like i did in my old
// presentation screen"). Removing a child takes her off this lesson onto an
// undated plan of her own, so she stays in Up next's line for it rather than
// being lost. Adding a child puts her on the plan, takes her off any other
// plan for the same lesson that isn't given yet (one plan per child per
// lesson; a plan that was hers alone folds in, notes and all), and brings
// her earlier practice forward to come before it, as adding a child anywhere
// else does. Neither saves.

import CoreData
import Foundation

@MainActor
enum LessonFlowRoster {

    /// Takes `child` off `plan` onto an undated plan of her own. Refuses to
    /// take off the last child: the lesson would have nobody in it.
    @discardableResult
    static func remove(_ child: UUID, from plan: CDLessonAssignment, context: NSManagedObjectContext) -> Bool {
        guard plan.resolvedStudentIDs.contains(child), plan.resolvedStudentIDs.count > 1 else { return false }
        LessonFlowLater.takeOff([child], from: plan, context: context)
        return true
    }

    /// Puts `children` on `plan`, off their other open plans for the lesson.
    static func add(_ children: [UUID], to plan: CDLessonAssignment, context: NSManagedObjectContext) {
        let joining = children.filter { !plan.resolvedStudentIDs.contains($0) }
        guard !joining.isEmpty else { return }
        let ids = Set(joining.map(\.uuidString))
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(format: "lessonID == %@", plan.lessonID)
        let others = context.safeFetch(request).filter {
            $0 !== plan && !$0.isDeleted && !$0.isPresented && !ids.isDisjoint(with: $0.studentIDs)
        }
        let folding = others.filter { Set($0.studentIDs).isSubset(of: ids) }
        // Off a plan shared with others first, so her year-plan entry goes
        // back to planned and this plan can pick it up.
        for other in others where !folding.contains(other) {
            PresentationRecordCleanup.removeStudents(ids.intersection(other.studentIDs), from: other, in: context)
            other.studentIDs.removeAll { ids.contains($0) }
            other.modifiedAt = Date()
        }
        MCPNotebookTools.writeRoster(plan.studentIDs + joining.map(\.uuidString), to: plan, in: context)
        // A plan that was hers alone folds in, notes and all.
        for other in folding {
            PresentationRecordCleanup.prepareToMerge(other, into: plan, in: context)
            context.delete(other)
        }
        let sequences = WorkToShowFirst.Sequences(lessons: DataQueryService(context: context).fetchAllLessons())
        _ = PracticeCheckInTiming.followPlannedLessons([plan], sequences: sequences, in: context)
    }
}
