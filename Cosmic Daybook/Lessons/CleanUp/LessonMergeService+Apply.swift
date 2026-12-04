//
//  LessonMergeService+Apply.swift
//  Cosmic Daybook
//
//  Making a merge's changes, and putting them back. Neither saves: the
//  caller saves once (`LibraryCleanUp`). A record is found by its id, every
//  copy of it (two devices can hold one before the duplicate cleanup), and
//  changed only where it still holds what the plan read; anything else
//  stops the merge, and the undo leaves it as it is now and says so.
//

import CoreData
import Foundation

nonisolated extension LessonMergeService {

    /// What `undo` put back and what it left, because the record had
    /// changed since the merge or is gone.
    struct UndoOutcome: Sendable, Equatable {
        var putBack = 0
        var leftAsTheyAre: [Change] = []
    }

    /// Makes `plan`'s changes in `context`, without saving. Returns the
    /// changes as made, for the undo list. Throws, with the changes made so
    /// far left for the caller to roll back, when a record no longer holds
    /// what the plan read.
    static func apply(_ plan: Plan, in context: NSManagedObjectContext) throws -> [Change] {
        var changes = plan.changes
        for change in changes {
            let targets = objects(for: change, in: context).filter { value(of: $0, change.field) == change.old }
            guard !targets.isEmpty else { throw MergeError.recordChanged("\(change.entity) \(change.field)") }
            for target in targets { try set(change.new, change.field, on: target, in: context) }
        }
        // The reserved strand: made now when the plan found none. Its id is
        // the one the plan expected unless another strand already took it.
        guard let uuid = UUID(uuidString: plan.retiredID), let retired = context.object(CDLesson.self, id: uuid)
        else { throw MergeError.notFound(plan.retiredID) }
        if let strand = StrandService.assign(retired), let id = strand.id?.uuidString, id != plan.retiredStrandID,
           let index = changes.firstIndex(where: { $0.entity == "Lesson" && $0.field == "strandID" }) {
            changes[index].new = .text(id)
        }
        return changes
    }

    /// Puts back what an undo list says a merge changed, in reverse order,
    /// without saving. A record that changed since, or is gone, is left as
    /// it is and listed. The reserved strand the merge made goes again when
    /// no lesson is filed in it.
    static func undo(_ list: UndoList, in context: NSManagedObjectContext) -> UndoOutcome {
        var outcome = UndoOutcome()
        for change in list.changes.reversed() {
            let targets = objects(for: change, in: context).filter { value(of: $0, change.field) == change.new }
            do {
                guard !targets.isEmpty else { throw MergeError.recordChanged(change.field) }
                for target in targets { try set(change.old, change.field, on: target, in: context) }
                outcome.putBack += 1
            } catch {
                outcome.leftAsTheyAre.append(change)
            }
        }
        if let id = list.madeStrandID, let strand = StrandService.strand(id: id, in: context) {
            let request = CDFetchRequest(CDLesson.self)
            request.predicate = NSPredicate(format: "strandID ==[c] %@", id)
            request.fetchLimit = 1
            if context.safeFetch(request).isEmpty { context.delete(strand) }
        }
        return outcome
    }

    // MARK: - Values

    static func recordID(of object: NSManagedObject) -> String {
        (object.value(forKey: "id") as? UUID)?.uuidString
            ?? "object:" + object.objectID.uriRepresentation().absoluteString
    }

    static func value(of object: NSManagedObject, _ field: String) -> Value {
        if object.entity.relationshipsByName[field] != nil {
            guard let lesson = object.value(forKey: field) as? CDLesson, let id = lesson.id else { return .none }
            return .lesson(id.uuidString)
        }
        switch object.value(forKey: field) {
        case let text as String: return .text(text)
        case let uuid as UUID: return .uuid(uuid)
        case let number as NSNumber:
            switch object.entity.attributesByName[field]?.attributeType {
            case .doubleAttributeType, .floatAttributeType, .decimalAttributeType: return .real(number.doubleValue)
            default: return .integer(number.int64Value)
            }
        default: return .none
        }
    }

    static func set(_ value: Value, _ field: String, on object: NSManagedObject, in context: NSManagedObjectContext)
    throws {
        switch value {
        case .none: object.setValue(nil, forKey: field)
        case .text(let text): object.setValue(text, forKey: field)
        case .uuid(let uuid): object.setValue(uuid, forKey: field)
        case .integer(let number): object.setValue(NSNumber(value: number), forKey: field)
        case .real(let number): object.setValue(NSNumber(value: number), forKey: field)
        case .lesson(let id):
            guard let uuid = UUID(uuidString: id), let lesson = context.object(CDLesson.self, id: uuid) else {
                throw MergeError.notFound(id)
            }
            object.setValue(lesson, forKey: field)
        }
    }

    /// Every copy of the record a change names.
    static func objects(for change: Change, in context: NSManagedObjectContext) -> [NSManagedObject] {
        if change.recordID.hasPrefix("object:") {
            guard let url = URL(string: String(change.recordID.dropFirst("object:".count))),
                  let objectID = context.persistentStoreCoordinator?.managedObjectID(forURIRepresentation: url),
                  let object = try? context.existingObject(with: objectID), !object.isDeleted else { return [] }
            return [object]
        }
        guard let uuid = UUID(uuidString: change.recordID) else { return [] }
        let request = NSFetchRequest<NSManagedObject>(entityName: change.entity)
        request.predicate = NSPredicate(format: "id == %@", uuid as CVarArg)
        return context.safeFetch(request).filter { !$0.isDeleted }
    }
}
