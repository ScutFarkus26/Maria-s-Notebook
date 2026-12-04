import SwiftUI
import CoreData

// Shared sort options for the students list (used by StudentsView and StudentsViewModel)
enum SortOrder: Hashable {
    case manual
    case alphabetical
    case age
    case birthday
}

/// The roster's level filter: the whole class, or one of the two levels the
/// class holds. A Lower child (none this year) shows under All only. Former
/// students have their own list, reached from the foot of the roster.
enum StudentsFilter: Hashable, CaseIterable {
    case all
    case upper
    case adolescent

    var title: String {
        switch self {
        case .all: return "All"
        case .upper: return "Upper"
        case .adolescent: return "Adolescent"
        }
    }

    /// Raw value persisted in AppStorage for the roster filter.
    var storageValue: String {
        switch self {
        case .all: return "all"
        case .upper: return "upper"
        case .adolescent: return "adolescent"
        }
    }

    /// The filter a stored value names. Values from filters the roster no
    /// longer offers ("lower", "presentNow", "dueForLesson", "withdrawn") read as All.
    init(storageValue: String) {
        switch storageValue {
        case "upper": self = .upper
        case "adolescent": self = .adolescent
        default: self = .all
        }
    }

    /// The level this filter narrows to, if it is a level filter.
    var level: CDStudent.Level? {
        switch self {
        case .all: return nil
        case .upper: return .upper
        case .adolescent: return .adolescent
        }
    }
}
