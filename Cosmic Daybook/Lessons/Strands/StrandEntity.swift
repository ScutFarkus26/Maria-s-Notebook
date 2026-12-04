// StrandEntity.swift
// Core Data entity for one strand of the library: an area's sub-area as a
// record of its own (private store, schema 26; plan "Library essentials",
// Step 3).

import Foundation
import CoreData

/// One strand: a named run of lessons in an area ("Lines" in Geometry),
/// what the library has called a sub-area or sequence. Lessons still carry
/// the strand's name as their `sequence` text, written alongside their
/// `strandID`, so every reader of that text keeps working; the record adds
/// what the text couldn't hold: the strand's place among the area's strands,
/// Danny's per-strand Up next switches, and an id that survives a rename
/// (`StrandService.rename`), so the order and each child's current Up next
/// strand (`CDStrandPick`) carry over.
///
/// The guide's own, never in the classroom share. The id is stable from the
/// strand's area and name (`StrandService.stableID`), so two devices that
/// build strands before they sync make the same record.
@objc(CDStrand)
nonisolated public class CDStrand: NSManagedObject {
    // MARK: - Core Data Properties
    @NSManaged public var id: UUID?
    /// As the guide spells it; lessons' `sequence` matches it.
    @NSManaged public var name: String
    @NSManaged public var area: String
    /// Its place among the area's strands, lowest first.
    @NSManaged public var orderIndex: Int64
    /// "Whole class for now" (Danny's Decision 2, 2026-12-04): Up next plans
    /// the strand's next lesson once for every child who hasn't had it.
    @NSManaged public var wholeClassForNow: Bool
    /// An `UpNextMode` raw value for this strand alone; nil follows its
    /// subject's setting. Nothing sets it yet.
    @NSManaged public var upNextModeRaw: String?
    /// The id of a strand to finish first ("needs strand X first"); nil for none.
    @NSManaged public var needsStrandID: String?
    @NSManaged public var createdAt: Date?
    @NSManaged public var modifiedAt: Date?

    // MARK: - Convenience Initializer

    @discardableResult
    convenience init(context: NSManagedObjectContext) {
        let entity = NSEntityDescription.entity(forEntityName: "Strand", in: context)!
        self.init(entity: entity, insertInto: context)
        let now = Date()
        self.id = UUID()
        self.name = ""
        self.area = ""
        self.orderIndex = 0
        self.wholeClassForNow = false
        self.upNextModeRaw = nil
        self.needsStrandID = nil
        self.createdAt = now
        self.modifiedAt = now
    }
}

// MARK: - Computed Properties

nonisolated extension CDStrand {
    /// The strand's own Up next mode, when it has one.
    var upNextMode: UpNextMode? {
        get { upNextModeRaw.flatMap(UpNextMode.init(rawValue:)) }
        set { upNextModeRaw = newValue?.rawValue }
    }
}
