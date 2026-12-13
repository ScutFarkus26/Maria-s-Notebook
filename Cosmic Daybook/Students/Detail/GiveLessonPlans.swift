// GiveLessonPlans.swift
// The plan Give a lesson works on: her open plan for the lesson if there is
// one (the children picked added, the notes put in), else a new one.

import CoreData
import Foundation

enum GiveLessonPlans {

    /// What Plan it, Start or Finish asks for.
    struct Made {
        let lesson: CDLesson
        let students: [CDStudent]
        let day: Date?
        let notes: String
    }

    /// Lessons whose name holds `text`, the first 40.
    static func search(_ text: String, in library: [CDLesson]) -> [GiveLessonChoice] {
        let text = text.trimmed()
        guard !text.isEmpty else { return [] }
        return library
            .filter { $0.name.localizedCaseInsensitiveContains(text) }
            .prefix(40)
            .compactMap { lesson in
                guard let id = lesson.id else { return nil }
                let place = [lesson.area, lesson.section].filter { !$0.isEmpty }.joined(separator: " · ")
                return GiveLessonChoice(id: id, name: lesson.name, place: place)
            }
    }

    /// The child's open plan for the lesson (not given yet), soonest first.
    static func openPlan(for lessonID: UUID, child: UUID, in context: NSManagedObjectContext) -> CDLessonAssignment? {
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(
            format: "lessonID == %@ AND stateRaw != %@",
            lessonID.uuidString, LessonAssignmentState.presented.rawValue
        )
        return context.safeFetch(request)
            .filter { !$0.isDeleted && $0.studentIDs.contains(child.uuidString) }
            .min { ($0.scheduledFor ?? .distantFuture) < ($1.scheduledFor ?? .distantFuture) }
    }

    /// What Finish changes on her open plan before How did it go? opens:
    /// taken back as it was if the sheet is cancelled, so a retry doesn't
    /// add the notes twice or leave the plan moved.
    struct Snapshot {
        let objectID: NSManagedObjectID
        let studentIDs: [String]
        let scheduledFor: Date?
        let scheduledForDay: Date?
        let stateRaw: String
        let notes: String

        init(_ plan: CDLessonAssignment) {
            objectID = plan.objectID
            studentIDs = plan.studentIDs
            scheduledFor = plan.scheduledFor
            scheduledForDay = plan.scheduledForDay
            stateRaw = plan.stateRaw
            notes = plan.notes
        }

        /// Puts the plan back as it was, unless it has been given since.
        /// Saves nothing. Returns whether anything was put back.
        @discardableResult
        func restore(in context: NSManagedObjectContext) -> Bool {
            guard let plan = context.existing(CDLessonAssignment.self, objectID), !plan.isDeleted,
                  !plan.isPresented else { return false }
            plan.studentIDs = studentIDs
            plan.scheduledFor = scheduledFor
            plan.scheduledForDay = scheduledForDay
            plan.stateRaw = stateRaw
            plan.notes = notes
            plan.modifiedAt = Date()
            return true
        }
    }

    /// `existing` with the children added, the day set and the notes added,
    /// or a new plan for them (in the Inbox when there's no day).
    static func planToUse(
        _ existing: CDLessonAssignment?, _ made: Made, context: NSManagedObjectContext
    ) -> CDLessonAssignment {
        if let existing {
            let have = Set(existing.studentIDs)
            existing.studentIDs += made.students.compactMap { $0.id?.uuidString }.filter { !have.contains($0) }
            if let day = made.day { existing.schedule(onDay: day) }
            if !made.notes.isEmpty {
                existing.notes = existing.notes.isEmpty ? made.notes : existing.notes + "\n" + made.notes
            }
            return existing
        }
        let plan = made.day.map {
            PresentationFactory.makeScheduled(
                lesson: made.lesson, students: made.students, scheduledFor: $0, context: context
            )
        } ?? PresentationFactory.makeDraft(lesson: made.lesson, students: made.students, context: context)
        plan.notes = made.notes
        return plan
    }
}
