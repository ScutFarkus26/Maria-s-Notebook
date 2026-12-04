//
//  LibraryChecks+Notes.swift
//  Cosmic Daybook
//
//  Library check: notes for you (`isTeacherNote`, plan "Library essentials",
//  Step 3) that children's records already point at. A note leaves the Class
//  Grid, the curriculum map and the progress counts, so a presentation, plan
//  or work on one stays in the notebook but no longer shows there; this lists
//  them so Danny can look before the roll-out (Step 3 review fixes). Read-only.
//

import CoreData
import Foundation

nonisolated extension LibraryChecks {

    /// A note for the guide that children's records point at, and what does.
    struct NoteRecords: Equatable, Sendable {
        var note: Item
        /// The children's short names, sorted; a child no longer in the
        /// notebook isn't named.
        var children: [String]
        var presentationRecords = 0
        var plans = 0
        var works = 0
    }

    static func notesWithRecords(_ notes: [NoteRecords]) -> [Finding] {
        notes.sorted { inLibraryOrder($0.note, $1.note) }.compactMap { entry in
            let counts = [
                (entry.presentationRecords, "presentation record", "presentation records"),
                (entry.plans, "lesson planned or given", "lessons planned or given"),
                (entry.works, "work", "works")
            ].filter { $0.0 > 0 }.map { "\($0.0) \($0.0 == 1 ? $0.1 : $0.2)" }
            guard !counts.isEmpty else { return nil }
            let who = entry.children.isEmpty ? "" : ", for " + joined(entry.children)
            return Finding(
                summary: "\"\(entry.note.displayName)\", \(entry.note.place): \(joined(counts))\(who)",
                lines: [entry.note.line]
            )
        }
    }

    /// "a", "a and b", "a, b and c".
    private static func joined(_ items: [String]) -> String {
        guard items.count > 2, let last = items.last else { return items.joined(separator: " and ") }
        return items.dropLast().joined(separator: ", ") + " and " + last
    }

    /// The presentation records, plans (planned or given) and works that
    /// point at `notes`, by note; a note nothing points at is left out. Runs
    /// on the context's queue.
    static func notesWithRecords(among notes: [CDLesson], in context: NSManagedObjectContext) -> [NoteRecords] {
        var byID: [String: NoteRecords] = [:]
        for note in notes {
            guard let id = note.id?.uuidString.uppercased() else { continue }
            byID[id] = NoteRecords(note: Item(note), children: [])
        }
        guard !byID.isEmpty else { return [] }
        // A lesson id written in lower case (an older hand edit) still counts.
        let ids = Array(byID.keys) + byID.keys.map { $0.lowercased() }
        func pointing<T: NSManagedObject>(_ type: T.Type) -> [T] {
            let request = CDFetchRequest(type)
            request.predicate = NSPredicate(format: "lessonID IN %@", ids)
            return context.safeFetch(request).filter { !$0.isDeleted }
        }
        var children: [String: Set<String>] = [:]
        for record in pointing(CDLessonPresentation.self) {
            let note = record.lessonID.uppercased()
            byID[note]?.presentationRecords += 1
            children[note, default: []].insert(record.studentID.uppercased())
        }
        for plan in pointing(CDLessonAssignment.self) {
            let note = plan.lessonID.uppercased()
            byID[note]?.plans += 1
            children[note, default: []].formUnion(plan.studentIDs.map { $0.uppercased() })
        }
        for work in pointing(CDWorkModel.self) {
            let note = work.lessonID.uppercased()
            byID[note]?.works += 1
            let participants = ((work.participants as? Set<CDWorkParticipantEntity>) ?? [])
                .filter { !$0.isDeleted }.map { $0.studentID.uppercased() }
            children[note, default: []].formUnion([work.studentID.uppercased()] + participants)
        }
        let names = childNames(in: context)
        return byID.compactMap { id, entry in
            guard entry.presentationRecords + entry.plans + entry.works > 0 else { return nil }
            var named = entry
            named.children = Set((children[id] ?? []).compactMap { names[$0] }).sorted()
            return named
        }
    }

    /// Child id (upper-cased) → short name ("Maya S").
    private static func childNames(in context: NSManagedObjectContext) -> [String: String] {
        var names: [String: String] = [:]
        for student in context.safeFetch(CDFetchRequest(CDStudent.self)) where !student.isDeleted {
            guard let id = student.id?.uuidString.uppercased() else { continue }
            let name = CDStudent.shortName(firstName: student.firstName, lastName: student.lastName)
            if !name.isEmpty { names[id] = name }
        }
        return names
    }
}
