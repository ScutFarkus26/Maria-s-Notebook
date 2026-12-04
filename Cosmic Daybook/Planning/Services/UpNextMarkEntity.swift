// UpNextMarkEntity.swift
// Core Data entity for one of Up next's marks (private store, schema 27;
// plan "Lessons essentials", step 8).

import CoreData
import Foundation

/// One entry Up next's ledger keeps under one of its keys: a child's Not
/// ready mark on a lesson, a hold, a move, a plan answered Not given, what a
/// target counts as, or a plan the morning write made. Until schema 27 these
/// lived only in iCloud key-value storage (`UpNextLedger`), which is still
/// written so an older build sees the same, and still read for an entry
/// with no record here (`UpNextMarkStore`).
///
/// `key` is the ledger's key (`UpNext.notReady.<child>`, `UpNext.held`…)
/// and `entry` the string it keeps there, so every reader of the ledger
/// reads records and key-value storage the same way. The id is stable from
/// the two (`UpNextMarkStore.stableID`), so two devices making the same mark
/// make the same record. A cleared mark keeps its record with `removedAt`
/// set, so a device or a key-value copy that still has it can't bring it
/// back; the newest `modifiedAt` wins, and a record the launch pass copied
/// from key-value storage has none, so anything Danny does wins over it.
@objc(CDUpNextMark)
nonisolated public class CDUpNextMark: NSManagedObject {
    // MARK: - Core Data Properties
    @NSManaged public var id: UUID?
    @NSManaged public var key: String
    @NSManaged public var entry: String
    @NSManaged public var removedAt: Date?
    @NSManaged public var createdAt: Date?
    @NSManaged public var modifiedAt: Date?

    // MARK: - Convenience Initializer

    @discardableResult
    convenience init(context: NSManagedObjectContext) {
        let entity = NSEntityDescription.entity(forEntityName: "UpNextMark", in: context)!
        self.init(entity: entity, insertInto: context)
        let now = Date()
        self.id = UUID()
        self.key = ""
        self.entry = ""
        self.removedAt = nil
        self.createdAt = now
        self.modifiedAt = now
    }
}
