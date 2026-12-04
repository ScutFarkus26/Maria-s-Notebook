//
//  LessonPrerequisiteNames.swift
//  Cosmic Daybook
//
//  The " · needs: <names>" ending of a `find_lessons` line: the lessons a
//  lesson's `prerequisiteLessonIDs` name, by name rather than id. An id
//  that no longer matches a lesson is left out.
//

import CoreData
import Foundation

struct LessonPrerequisiteNames {
    private let namesByID: [UUID: String]

    /// From a table of lessons already read (an area listing).
    init(lessons: [CDLesson]) {
        namesByID = Dictionary(
            lessons.compactMap { lesson in lesson.id.map { ($0, lesson.name) } },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// For a few found lessons: one fetch of every lesson they name.
    init(for lessons: [CDLesson], in modelContext: NSManagedObjectContext) {
        let wanted = Set(lessons.flatMap(\.prerequisiteLessonUUIDs))
        guard !wanted.isEmpty else {
            namesByID = [:]
            return
        }
        let request = CDFetchRequest(CDLesson.self)
        request.predicate = NSPredicate(format: "id IN %@", Array(wanted))
        namesByID = Dictionary(
            modelContext.safeFetch(request).compactMap { lesson in lesson.id.map { ($0, lesson.name) } },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// " · needs: A, B", or "" when the lesson needs none that resolve.
    func suffix(for lesson: CDLesson) -> String {
        let names = lesson.prerequisiteLessonUUIDs.compactMap { namesByID[$0] }
        return names.isEmpty ? "" : " · needs: " + names.joined(separator: ", ")
    }
}
