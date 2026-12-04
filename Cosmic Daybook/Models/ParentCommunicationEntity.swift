// ParentCommunicationEntity.swift
// Core Data entity for parent communications (drafts and sent). Nothing in the
// app makes or shows these any more; the entity stays for sync and backups.

import Foundation
import CoreData

@objc(CDParentCommunication)
nonisolated public class CDParentCommunication: NSManagedObject {
    // MARK: - Core Data Properties
    @NSManaged public var id: UUID?
    @NSManaged public var studentID: String
    @NSManaged public var templateName: String
    @NSManaged public var subject: String
    @NSManaged public var body: String
    @NSManaged public var communicationTypeRaw: String
    @NSManaged public var sentAt: Date?
    @NSManaged public var createdAt: Date?
    @NSManaged public var modifiedAt: Date?
    @NSManaged public var notes: String
    @NSManaged public var monthKey: String?
    @NSManaged public var statusRaw: String
    @NSManaged public var recipientsSnapshot: String
    @NSManaged public var includedItemRefs: String
    @NSManaged public var aiGenerated: Bool
    @NSManaged public var includeStudentReflection: Bool
    @NSManaged public var attachPDF: Bool

    // MARK: - Convenience Initializer

    @discardableResult
    convenience init(context: NSManagedObjectContext) {
        let entity = NSEntityDescription.entity(forEntityName: "ParentCommunication", in: context)!
        self.init(entity: entity, insertInto: context)
        self.id = UUID()
        self.studentID = ""
        self.templateName = ""
        self.subject = ""
        self.body = ""
        self.communicationTypeRaw = "custom"
        self.sentAt = nil
        self.createdAt = Date()
        self.modifiedAt = Date()
        self.notes = ""
        self.monthKey = nil
        self.statusRaw = "draft"
        self.recipientsSnapshot = ""
        self.includedItemRefs = ""
        self.aiGenerated = false
        self.includeStudentReflection = false
        self.attachPDF = false
    }
}
