import Foundation

enum LessonPresentationState: String, Codable, CaseIterable, Sendable {
    case presented
    case practicing
    case readyForAssessment
    case proficient = "mastered"

    /// What is written for this state since plan "Lessons essentials", step
    /// 8: Practicing and Ready for assessment are no longer written (a
    /// child's practice is her `outcome` and her practice work), so either
    /// is written as Presented. Rows that already hold them read as before.
    var written: LessonPresentationState {
        switch self {
        case .practicing, .readyForAssessment: .presented
        case .presented, .proficient: self
        }
    }
}
