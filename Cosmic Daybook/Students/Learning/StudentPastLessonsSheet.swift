// StudentPastLessonsSheet.swift
// All past lessons, from the Learning tab: every lesson she was given,
// newest first, as a plain list. A row opens its presentation.

import CoreData
import SwiftUI

struct StudentPastLessonsSheet: View {
    let lessons: [LearningGivenLesson]

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dismiss) private var dismiss
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif
    @State private var openPresentation: CDLessonAssignment?

    var body: some View {
        NavigationStack {
            List(lessons) { lesson in
                Button {
                    open(lesson)
                } label: {
                    LearningGivenRow(lesson: lesson)
                }
                .buttonStyle(.plain)
            }
            .overlay {
                if lessons.isEmpty {
                    ContentUnavailableView(
                        "No lessons yet",
                        systemImage: "book.closed",
                        description: Text("Lessons she is given appear here.")
                    )
                }
            }
            .navigationTitle("Past Lessons")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        #if os(iOS)
        .sheet(item: $openPresentation) { assignment in
            PresentationDetailView(lessonAssignment: assignment) {
                openPresentation = nil
            }
            .studentDetailSheetSizing()
        }
        #endif
    }

    private func open(_ lesson: LearningGivenLesson) {
        #if os(macOS)
        openWindow(id: "PresentationDetailWindow", value: lesson.id)
        #else
        openPresentation = Self.presentation(lesson.id, in: viewContext)
        #endif
    }

    /// The presentation behind a row, fetched when it is tapped.
    static func presentation(_ id: UUID, in context: NSManagedObjectContext) -> CDLessonAssignment? {
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
        request.fetchLimit = 1
        return context.safeFetchFirst(request)
    }
}
