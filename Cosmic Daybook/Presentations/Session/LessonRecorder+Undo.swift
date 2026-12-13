//
//  LessonRecorder+Undo.swift
//  Cosmic Daybook
//
//  The recorder's Undo (plan "Lessons essentials", step 1): what one `give`
//  changed, kept as values so it can be taken back after the save.
//
//  An `UndoManager` kept past `give` didn't work: once `give` put the
//  context's own manager back, the kept one had nothing it could undo
//  (most likely the context takes its actions off a manager it is detached
//  from). This keeps what the write inserted, each changed object's saved
//  values, and each deleted object's attributes (not its relationships),
//  read just before the save. `LessonRecorderUndoTests` checks every
//  entity's row count comes back after a Given that touches everything.
//

import CoreData
import Foundation

extension LessonRecorder {

    /// Takes back everything one `give` wrote.
    struct Undo {
        fileprivate var inserted: [NSManagedObjectID] = []
        /// object → its values as last saved, for the keys the write changed.
        fileprivate var updated: [NSManagedObjectID: [String: Any]] = [:]
        /// Deleted objects: entity name and their saved attribute values.
        fileprivate var deleted: [(entity: String, values: [String: Any])] = []
        /// Present again's key-value copy the write added, which taking back
        /// the records doesn't reach (`LessonRecorder.PresentAgainCopy`).
        var presentAgainCopy: (copy: PresentAgainCopy, added: [String])?

        var isEmpty: Bool { inserted.isEmpty && updated.isEmpty && deleted.isEmpty }

        /// Reads the context's pending changes, made by the write just
        /// before. `before` holds what was already pending when it began,
        /// which isn't the write's to take back. Gives the new objects
        /// permanent ids, so they can still be found after the save.
        init(
            capturing context: NSManagedObjectContext,
            pendingBefore before: Set<NSManagedObjectID> = []
        ) throws {
            context.processPendingChanges()
            let inserted = context.insertedObjects.filter { !before.contains($0.objectID) }
            try context.obtainPermanentIDs(for: Array(inserted))
            self.inserted = inserted.map(\.objectID)
            for object in context.updatedObjects where !before.contains(object.objectID) {
                let keys = Array(object.changedValues().keys)
                guard !keys.isEmpty else { continue }
                updated[object.objectID] = object.committedValues(forKeys: keys)
            }
            for object in context.deletedObjects where !before.contains(object.objectID) {
                guard let name = object.entity.name else { continue }
                let keys = Array(object.entity.attributesByName.keys)
                deleted.append((name, object.committedValues(forKeys: keys)))
            }
        }

        /// The ids of everything pending in `context` now.
        static func pending(in context: NSManagedObjectContext) -> Set<NSManagedObjectID> {
            context.processPendingChanges()
            let objects = context.insertedObjects.union(context.updatedObjects).union(context.deletedObjects)
            return Set(objects.map(\.objectID))
        }

        /// Puts the values back into `context`. Saves nothing.
        func apply(to context: NSManagedObjectContext) {
            for id in inserted {
                guard let object = try? context.existingObject(with: id), !object.isDeleted else { continue }
                context.delete(object)
            }
            for (id, values) in updated {
                guard let object = try? context.existingObject(with: id), !object.isDeleted else { continue }
                for (key, value) in values {
                    object.setValue(value is NSNull ? nil : value, forKey: key)
                }
            }
            for item in deleted {
                let object = NSEntityDescription.insertNewObject(forEntityName: item.entity, into: context)
                for (key, value) in item.values where !(value is NSNull) {
                    object.setValue(value, forKey: key)
                }
            }
            context.processPendingChanges()
        }
    }
}
