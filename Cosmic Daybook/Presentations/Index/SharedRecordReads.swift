//
//  SharedRecordReads.swift
//  Cosmic Daybook
//
//  The whole-record index and the lesson catalog, read once and shared
//  until they change (plan "Lessons essentials", step 7).
//
//  Up next, the recorder and Claude's filing each read every lesson and the
//  whole presentation record, and Up next read both again after every Given.
//  These read them once per view context and keep them until
//  `ManagedObjectChangeFlag` says an input moved: an edit on the context, a
//  save on its coordinator (CloudKit imports included), or a reset. A
//  context holding unsaved edits to what is read gets a fresh read every
//  time and nothing is kept, so a caller in the middle of a write always
//  sees its own rows.
//
//  Only a main-queue context with no parent (the view context) is shared;
//  any other context reads fresh, as before.
//

import CoreData
import Foundation

@MainActor
enum SharedRecordReads {

    private final class Entry<Value> {
        weak var context: NSManagedObjectContext?
        let flag: ManagedObjectChangeFlag
        var value: Value?

        init(context: NSManagedObjectContext, entityNames: Set<String>) {
            self.context = context
            flag = ManagedObjectChangeFlag(entityNames: entityNames, context: context)
        }
    }

    private static var indexes: [ObjectIdentifier: Entry<PresentationRecordIndex>] = [:]
    private static var catalogs: [ObjectIdentifier: Entry<[CDLesson]>] = [:]

    static let recordEntities: Set<String> = Set([
        CDFetchRequest(CDLessonPresentation.self).entityName,
        CDFetchRequest(CDLessonAssignment.self).entityName,
        CDFetchRequest(CDYearPlanEntry.self).entityName
    ].compactMap { $0 })

    static let lessonEntities: Set<String> = Set([CDFetchRequest(CDLesson.self).entityName].compactMap { $0 })

    // MARK: - Reads

    /// The whole-record index (every child, every lesson) for `context`.
    static func recordIndex(in context: NSManagedObjectContext) -> PresentationRecordIndex {
        read(in: context, entities: recordEntities, from: &indexes) {
            PresentationRecordIndex(in: context)
        }
    }

    /// Every lesson (`DataQueryService.fetchAllLessons`), none deleted.
    static func lessons(in context: NSManagedObjectContext) -> [CDLesson] {
        read(in: context, entities: lessonEntities, from: &catalogs) {
            DataQueryService(context: context).fetchAllLessons()
        }.filter { !$0.isDeleted }
    }

    // MARK: - Keeping

    private static func read<Value>(
        in context: NSManagedObjectContext,
        entities: Set<String>,
        from store: inout [ObjectIdentifier: Entry<Value>],
        build: () -> Value
    ) -> Value {
        guard context.concurrencyType == .mainQueueConcurrencyType, context.parent == nil else { return build() }
        let key = ObjectIdentifier(context)
        store = store.filter { $0.value.context != nil }
        let entry: Entry<Value>
        if let kept = store[key], kept.context === context {
            entry = kept
        } else {
            entry = Entry(context: context, entityNames: entities)
            store[key] = entry
        }
        let stale = entry.flag.consume(pendingIn: context)
        if !stale, let value = entry.value { return value }
        let value = build()
        // Unsaved edits are in this read but not in the store: don't keep it,
        // and leave the flag set so the next read looks again.
        if ManagedObjectChangeFlag.hasPendingChanges(to: entities, in: context) {
            entry.value = nil
            entry.flag.markDirty()
        } else {
            entry.value = value
        }
        return value
    }
}
