import Foundation

/// A stable pointer back to a classroom record (Claude's missing-observation read).
enum EvidenceEntityKind: String, Codable, Sendable {
    case note
    case presentation
    case work
    case lesson
    case student
    case todo
}

nonisolated struct EvidenceReference: Identifiable, Codable, Hashable, Sendable {
    let entityKind: EvidenceEntityKind
    let entityID: UUID
    let date: Date?
    let title: String
    let excerpt: String

    var id: String { "\(entityKind.rawValue)-\(entityID.uuidString)" }
}
