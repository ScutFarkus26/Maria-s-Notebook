// PlanningRecommendationEntity.swift
// A lesson the AI lesson planner once recommended for some children. The
// planner was retired in plan "Library essentials", Step 4 (2026-12-04);
// the entity, its rows and its backup row stay, kept with no screen
// (DATA_MODELS.md › Kept, no screen). Nothing makes new ones.

import Foundation
import CoreData

@objc(CDPlanningRecommendation)
nonisolated public class CDPlanningRecommendation: NSManagedObject {
    // MARK: - Core Data Properties
    @NSManaged public var id: UUID?
    @NSManaged public var createdAt: Date?
    @NSManaged public var modifiedAt: Date?
    @NSManaged public var lessonID: String
    @NSManaged public var _studentIDsData: Data?
    @NSManaged public var reasoning: String
    @NSManaged public var confidence: Double
    @NSManaged public var priority: Int64
    @NSManaged public var subjectContext: String
    @NSManaged public var groupContext: String
    @NSManaged public var planningSessionID: String
    /// A `PlanningDepth` raw value.
    @NSManaged public var depthLevel: String
    @NSManaged public var decisionRaw: String?
    @NSManaged public var decisionAt: Date?
    @NSManaged public var teacherNote: String?
    @NSManaged public var outcomeRaw: String?
    @NSManaged public var outcomeRecordedAt: Date?
    @NSManaged public var presentationID: String?

    // MARK: - Convenience Initializer
    @discardableResult
    convenience init(context: NSManagedObjectContext) {
        let entity = NSEntityDescription.entity(forEntityName: "PlanningRecommendation", in: context)!
        self.init(entity: entity, insertInto: context)
        self.id = UUID()
        self.createdAt = Date()
        self.modifiedAt = Date()
        self.lessonID = ""
        self._studentIDsData = nil
        self.reasoning = ""
        self.confidence = 0.0
        self.priority = 0
        self.subjectContext = ""
        self.groupContext = ""
        self.planningSessionID = ""
        self.depthLevel = ""
        self.decisionRaw = nil
        self.decisionAt = nil
        self.teacherNote = nil
        self.outcomeRaw = nil
        self.outcomeRecordedAt = nil
        self.presentationID = nil
    }
}

// MARK: - Computed Properties

nonisolated extension CDPlanningRecommendation {
    /// CDStudent IDs decoded from binary data
    var studentIDs: [String] {
        get { CloudKitStringArrayStorage.decode(from: _studentIDsData) }
        set { _studentIDsData = CloudKitStringArrayStorage.encode(newValue) }
    }
}

// MARK: - Planning Depth

/// How much work the retired planner did for a recommendation, as stored in
/// `depthLevel`. Kept because the backup restores a recommendation only when
/// its depth is one of these (`PlanningRecommendationBackupRow`).
nonisolated enum PlanningDepth: String, CaseIterable, Sendable {
    case quick
    case standard
    /// Offered once, then planned as `.standard`; still found in saved rows.
    case deep
}
