//
//  UpNextReadyWriter.swift
//  Cosmic Daybook
//
//  Mark ready, shared by the Up next sheet and MCP's `mark_ready`: a lesson
//  is ready for a child when an open plan of it with no day (an Inbox plan)
//  names her, which is what Add to Inbox already makes from a meeting or a
//  child's page. For a "When ready" subject (Language) that is what puts the
//  lesson in her rotation; the Mac's morning write then brings it onto the
//  day it is picked for. No schema of its own.
//

import CoreData
import Foundation

@MainActor
enum UpNextReadyWriter {

    struct Marked {
        /// The Inbox plan made for the children not ready yet; nil when all were.
        let plan: CDLessonAssignment?
        /// The children it was already ready, or planned, for.
        let already: [UUID]
    }

    enum ReadyError: LocalizedError {
        case noChildren, saveFailed

        var errorDescription: String? {
            switch self {
            case .noChildren: "Choose at least one child."
            case .saveFailed: "Couldn't mark the lesson ready. Try again."
            }
        }
    }

    /// Marks the lesson ready for the children: one Inbox plan for those it
    /// isn't already ready or planned for. Children already on an open plan
    /// of it (Inbox or calendar) are left as they are.
    @discardableResult
    static func markReady(
        lessonID: UUID, children: [UUID], context: NSManagedObjectContext
    ) throws -> Marked {
        guard !children.isEmpty else { throw ReadyError.noChildren }
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(format: "lessonID == %@", lessonID.uuidString)
        let open = context.safeFetch(request).filter { !$0.isDeleted && !$0.isGiven }
        let onAPlan = Set(open.flatMap(\.studentIDs))
        let already = children.filter { onAPlan.contains($0.uuidString) }
        let new = children.filter { !onAPlan.contains($0.uuidString) }
        guard !new.isEmpty else { return Marked(plan: nil, already: already) }
        let plan = PresentationFactory.makeDraft(lessonID: lessonID, studentIDs: new, context: context)
        guard context.safeSave() else {
            context.delete(plan)
            throw ReadyError.saveFailed
        }
        return Marked(plan: plan, already: already)
    }
}
