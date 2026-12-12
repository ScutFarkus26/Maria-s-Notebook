import Foundation
import Testing
@testable import CosmicDaybook

/// The plain-English wording feature screens show for their own errors
/// (Documentation/Implementation/PLAIN_ENGLISH_PLAN.md, Part 6). Each message
/// says what happened and what to do, with no raw system text.
@Suite("Feature screen messages")
@MainActor
struct FeatureScreenMessagesTests {

    @Test("A duplicate lesson name says where it is and what to do")
    func duplicateLessonName() {
        let error = LessonRepository.CreationError.duplicateName(
            existingID: nil, name: "The Rhombus", area: "Geometry", sequence: "Area"
        )
        #expect(error.errorDescription == "\"The Rhombus\" is already in Geometry › Area. Choose a different name.")
    }
}
