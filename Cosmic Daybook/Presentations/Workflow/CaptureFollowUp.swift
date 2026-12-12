import CoreData
import Foundation

// The per-child decision after a presentation. One vocabulary for one
// decision: the presentation sheet and MCP's record_presentation both write a
// `CaptureFollowUp` through `CaptureFollowUpPersistence`.

/// A guide-confirmed next step. `.none` is deliberately the default: the app
/// never invents practice, readiness, or follow-up work from an observation.
nonisolated enum CaptureFollowUp: String, CaseIterable, Identifiable, Sendable {
    case none
    case continueObserving
    case practice
    case represent
    case readyForNextLesson
    case followUpWork

    var id: String { rawValue }
}

nonisolated extension CaptureFollowUp {
    /// The choices the presentation sheet offers, in the order its chips show them.
    static let presentationChoices: [CaptureFollowUp] = [
        .practice, .followUpWork, .represent, .readyForNextLesson, .continueObserving
    ]

    /// The chip's label.
    var chipTitle: String {
        switch self {
        case .none: "No decision"
        case .continueObserving: "Keep watching"
        case .practice: "Practice"
        case .represent: "Re-present"
        case .readyForNextLesson: "Ready for next"
        case .followUpWork: "Follow-up work"
        }
    }

    /// Whether the decision gives the child a piece of work to check later.
    var createsWork: Bool {
        self == .practice || self == .followUpWork
    }
}

/// The recorded presentation that `CaptureFollowUpPersistence` files each
/// child's decision against.
struct CapturePersistenceContext {
    let lessonID: UUID
    let lessonName: String
    let presentationID: UUID
    let context: NSManagedObjectContext
}
