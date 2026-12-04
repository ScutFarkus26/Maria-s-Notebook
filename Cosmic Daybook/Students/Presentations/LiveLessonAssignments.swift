// LiveLessonAssignments.swift
// The whole-assignment-table read the presentation editor needs, taken once
// at the moment an action runs.

import SwiftUI
import CoreData

extension PresentationDetailContentView {
    /// Every assignment, read at the moment an action needs it (what the
    /// parent's live query held at that moment). Not for body code.
    var lessonAssignmentsAll: [CDLessonAssignment] {
        LessonAssignmentTable.fetchAll(in: viewContext)
    }
}

/// The unsorted whole assignment table, read once for an action.
enum LessonAssignmentTable {
    static func fetchAll(in context: NSManagedObjectContext) -> [CDLessonAssignment] {
        context.safeFetch(CDFetchRequest(CDLessonAssignment.self))
    }
}
