// StudentLessonDraft.swift
// "Give a lesson" from a child's page: a new presentation with her already on
// it and the lesson picker focused (`PresentationDraftSheet`), the same draft
// the roster's Give Lesson… makes. A draft closed before a lesson was picked
// is removed, so a change of mind leaves no empty plan naming her.

import CoreData
import Foundation

@MainActor
enum StudentLessonDraft {

    /// A new draft presentation for `studentID`, saved; nil when it has no id.
    static func start(
        for studentID: UUID, in context: NSManagedObjectContext, saveCoordinator: SaveCoordinator
    ) -> UUID? {
        let draft = PresentationFactory.makeDraft(lessonID: UUID(), studentIDs: [studentID], context: context)
        saveCoordinator.save(context, reason: "Create presentation draft")
        return draft.id
    }

    /// Removes the draft when it is still a draft with no lesson picked. The
    /// draft sheet only removes one with no children, and this one starts
    /// with a child.
    static func discardIfEmpty(
        _ draftID: UUID, in context: NSManagedObjectContext, saveCoordinator: SaveCoordinator
    ) {
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(format: "id == %@", draftID as CVarArg)
        guard let draft = context.safeFetch(request).first,
              draft.state == .draft, draft.lesson == nil else { return }
        context.delete(draft)
        saveCoordinator.save(context, reason: "Discard empty presentation draft")
    }
}
