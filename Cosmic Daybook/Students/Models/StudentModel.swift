import Foundation
import CoreData

// MARK: - CDStudent Enums

nonisolated extension CDStudent {
    enum Level: String, Codable, CaseIterable, Sendable {
        case lower = "Lower"
        case upper = "Upper"
        case adolescent = "Adolescent"

        /// The level's name on screen: "Upper Elementary", "Adolescent".
        /// Headings and full lines use this; `shortTitle` is the one short
        /// form. The raw value is what's stored, never what's shown.
        var title: String {
            switch self {
            case .lower: return "Lower Elementary"
            case .upper: return "Upper Elementary"
            case .adolescent: return "Adolescent"
            }
        }

        /// The level's short name on screen: "Upper", "Adolescent". Badges,
        /// pickers, menus and compact lines ("Upper · 2nd year").
        var shortTitle: String {
            switch self {
            case .lower: return "Lower"
            case .upper: return "Upper"
            case .adolescent: return "Adolescent"
            }
        }

        /// The level a student typically moves to at a year rollover; nil at the top of the ladder.
        var suggestedPromotionTarget: Level? {
            switch self {
            case .lower: return .upper
            case .upper: return .adolescent
            case .adolescent: return nil
            }
        }
    }

    enum EnrollmentStatus: String, Codable, CaseIterable, Sendable {
        case enrolled
        case withdrawn
        case transferred
    }
}

// MARK: - Sort Descriptors

nonisolated extension CDStudent {
    /// First name, then last name (most common sort order across the app)
    nonisolated(unsafe) static let sortByName: [NSSortDescriptor] = [
        NSSortDescriptor(keyPath: \CDStudent.firstName, ascending: true),
        NSSortDescriptor(keyPath: \CDStudent.lastName, ascending: true)
    ]
}
