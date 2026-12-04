// StrandPickEntity.swift
// Core Data entity for a child's current Up next strand in a subject
// (private store, schema 26).

import Foundation
import CoreData

/// One of a child's current Up next strands in a subject: Danny's pick,
/// which until schema 26 lived only in iCloud key-value storage
/// (`UpNext.strands.<child>`, still read when a child and subject have no
/// record here). Keyed to the strand by id, so a rename keeps the pick. A
/// child keeps one or two per subject, in `orderIndex` order; one with an
/// empty `strandID` is "no strand" chosen on purpose.
///
/// The id is stable from the child, subject and strand
/// (`StrandPickStore.stableID`), so two devices recording the same pick
/// make the same record.
@objc(CDStrandPick)
nonisolated public class CDStrandPick: NSManagedObject {
    // MARK: - Core Data Properties
    @NSManaged public var id: UUID?
    @NSManaged public var studentID: String
    /// An `UpNextSubject` raw value.
    @NSManaged public var subjectRaw: String
    /// A `CDStrand` id; "" for "no strand".
    @NSManaged public var strandID: String
    @NSManaged public var orderIndex: Int64
    @NSManaged public var createdAt: Date?
    @NSManaged public var modifiedAt: Date?

    // MARK: - Convenience Initializer

    @discardableResult
    convenience init(context: NSManagedObjectContext) {
        let entity = NSEntityDescription.entity(forEntityName: "StrandPick", in: context)!
        self.init(entity: entity, insertInto: context)
        let now = Date()
        self.id = UUID()
        self.studentID = ""
        self.subjectRaw = ""
        self.strandID = ""
        self.orderIndex = 0
        self.createdAt = now
        self.modifiedAt = now
    }
}

// MARK: - Computed Properties

nonisolated extension CDStrandPick {
    var subject: UpNextSubject? { UpNextSubject(rawValue: subjectRaw) }
}
