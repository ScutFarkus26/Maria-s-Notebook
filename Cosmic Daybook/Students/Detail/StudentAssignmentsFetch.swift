// StudentAssignmentsFetch.swift
// One child's presentations, read without loading everyone else's
// (students essentials 2026-12-03, item 6). The student page used to fetch
// every presentation in the notebook as an object and keep hers.

import CoreData
import Foundation

// Nonisolated: the Learning tab's snapshot reads through it on a background
// context (`CurriculumMapLoader.snapshot(forStudent:in:)`).
nonisolated enum StudentAssignmentsFetch {

    /// Her presentations among those `predicate` matches, sorted by
    /// `sortDescriptors`. Who is on a presentation lives in an encoded blob a
    /// fetch can't read, so the store narrows by `predicate`, each match's
    /// roster is read as one column, and only hers come back as objects.
    /// With unsaved changes (a dictionary fetch can't see them) every match
    /// is read as an object and kept when it names her, so the answer is the
    /// same either way.
    static func assignments(
        of studentID: UUID,
        matching predicate: NSPredicate,
        sortedBy sortDescriptors: [NSSortDescriptor] = [],
        in context: NSManagedObjectContext
    ) -> [CDLessonAssignment] {
        if !context.hasChanges, let ids = objectIDs(of: studentID, matching: predicate, in: context) {
            guard !ids.isEmpty else { return [] }
            let request = CDFetchRequest(CDLessonAssignment.self)
            request.predicate = NSPredicate(format: "self IN %@", ids)
            request.sortDescriptors = sortDescriptors
            return context.safeFetch(request)
        }
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = predicate
        request.sortDescriptors = sortDescriptors
        return context.safeFetch(request).filter { !$0.isDeleted && $0.resolvedStudentIDs.contains(studentID) }
    }

    /// The object IDs of her matches, from two columns per row; nil when the
    /// fetch fails, so the caller reads objects instead.
    private static func objectIDs(
        of studentID: UUID, matching predicate: NSPredicate, in context: NSManagedObjectContext
    ) -> [NSManagedObjectID]? {
        let request = NSFetchRequest<NSDictionary>(entityName: "LessonAssignment")
        request.resultType = .dictionaryResultType
        request.predicate = predicate
        request.propertiesToFetch = [NSExpressionDescription.objectIDColumn(), "_studentIDsData"]
        guard let rows = try? context.fetch(request) else { return nil }
        return rows.compactMap { row in
            // Same decoding `resolvedStudentIDs` does, straight off the blob.
            let ids = CloudKitStringArrayStorage.decode(from: row["_studentIDsData"] as? Data)
            guard ids.contains(where: { UUID(uuidString: $0) == studentID }) else { return nil }
            return row["objectID"] as? NSManagedObjectID
        }
    }
}
