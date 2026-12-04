// StrandGroupPlanner.swift
// Plan group of N on a cultural strand's card (plan "Library essentials",
// Step 6): the children who asked for a lesson become one group.
//
// Each ask is already a waiting plan (an Inbox plan naming the child, from
// Mark ready), so `PresentationPlanner.planOrReuse` would make nothing new.
// The group is formed the way Up next forms one from the same asks
// (`UpNextWriter`'s Inbox step): the Inbox plan holding only children of the
// group, the largest, becomes the group's plan, and every other child is
// moved onto it with `PresentationGroupMove`, so her notes and year-plan
// entries follow and an emptied plan is folded away. A child of the group
// on no Inbox plan of the lesson goes through `planOrReuse`. The plan stays
// in the Inbox; the caller opens it, where Danny gives it a day.
//
// One lesson is planned: when its pages are shared with the next steps, the
// record covers that lesson only (a presentation records one lesson).

import CoreData
import Foundation

@MainActor
enum StrandGroupPlanner {

    /// Gathers `children` onto one plan of the lesson and saves. Nil when
    /// there is no one, the lesson can't be given, or the save fails.
    static func planGroup(
        lessonID: UUID, children: Set<String>, in context: NSManagedObjectContext
    ) -> CDLessonAssignment? {
        guard !children.isEmpty, let lesson = context.object(CDLesson.self, id: lessonID), lesson.isGivable
        else { return nil }
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(format: "lessonID == %@ AND scheduledFor == nil", lessonID.uuidString)
        let inbox = context.safeFetch(request)
            .filter { !$0.isDeleted && !$0.isGiven && !$0.studentIDs.filter(children.contains).isEmpty }
            .sorted { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }

        let target: CDLessonAssignment
        if let largest = inbox.filter({ Set($0.studentIDs).isSubset(of: children) })
            .max(by: { $0.studentIDs.count < $1.studentIDs.count }) {
            target = largest
        } else if !inbox.isEmpty {
            target = PresentationFactory.makeDraft(lessonID: lessonID, studentIDs: [], context: context)
        } else {
            let ids = Set(children.compactMap(UUID.init(uuidString:)))
            guard let made = PresentationPlanner.planOrReuse(
                lesson: lesson, studentIDs: ids, purpose: nil, in: context
            ) else { return nil }
            target = made.plan
        }
        for child in children.sorted() where !target.studentIDs.contains(child) {
            guard let childID = UUID(uuidString: child) else { continue }
            if let source = inbox.first(where: { $0 !== target && $0.studentIDs.contains(child) }) {
                _ = PresentationGroupMove.move(childID, from: source, to: target, in: context)
            } else {
                target.studentIDs.append(child)
                target.updateDenormalizedKeys()
                target.modifiedAt = Date()
            }
        }
        return context.safeSave() ? target : nil
    }

    /// Add a child: marks the lesson ready for the children chosen, through
    /// Mark ready's own writer. Returns a plain sentence for the screen.
    static func markReady(
        lessonID: UUID, lessonName: String, children: [UUID], names: [String: String],
        in context: NSManagedObjectContext
    ) -> String {
        do {
            let marked = try UpNextReadyWriter.markReady(lessonID: lessonID, children: children, context: context)
            let added = children.filter { !marked.already.contains($0) }
            if added.isEmpty { return "Already asked for \(lessonName)." }
            let who = added.compactMap { names[$0.uuidString] }.sorted().joined(separator: ", ")
            return "\(who.isEmpty ? "They" : who) asked for \(lessonName)."
        } catch {
            return (error as? LocalizedError)?.errorDescription ?? "Couldn't add the ask. Try again."
        }
    }
}
