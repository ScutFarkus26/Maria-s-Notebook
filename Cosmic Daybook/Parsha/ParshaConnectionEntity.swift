// ParshaConnectionEntity.swift
// Core Data entity linking a lesson to a parsha or chag (private store,
// schema 26; approved for the Judaic add-on, 2026-12-03).

import Foundation
import CoreData

/// One lesson's tie to one weekly parsha or one chag, so a lesson can
/// connect to many (a lesson's old `parshaKey` held one). `key` is a
/// `HebrewParshaService` parsha key, or a chag key such as "chanukah" or
/// "pesach"; `note` says how to bring the lesson in that week. No screen
/// reads these yet: the Judaic add-on comes later. The guide's own, never in
/// the classroom share.
@objc(CDParshaConnection)
nonisolated public class CDParshaConnection: NSManagedObject {
    /// What a connection's key names.
    enum Kind: String, CaseIterable, Sendable {
        case parsha
        case chag
    }

    // MARK: - Core Data Properties
    @NSManaged public var id: UUID?
    @NSManaged public var key: String
    /// A `Kind` raw value.
    @NSManaged public var kind: String
    @NSManaged public var note: String?
    @NSManaged public var createdAt: Date?
    @NSManaged public var modifiedAt: Date?

    // MARK: - Relationships
    @NSManaged public var lesson: CDLesson?

    // MARK: - Convenience Initializer

    @discardableResult
    convenience init(context: NSManagedObjectContext) {
        let entity = NSEntityDescription.entity(forEntityName: "ParshaConnection", in: context)!
        self.init(entity: entity, insertInto: context)
        let now = Date()
        self.id = UUID()
        self.key = ""
        self.kind = Kind.parsha.rawValue
        self.note = nil
        self.createdAt = now
        self.modifiedAt = now
    }
}
