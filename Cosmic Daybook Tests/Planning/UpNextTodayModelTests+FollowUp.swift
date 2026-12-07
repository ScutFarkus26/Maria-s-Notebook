import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Given on Today with Follow-up: the sheet's "What to do" line reaches the
/// follow-up work through `UpNextTodayModel.record`.
extension UpNextTodayModelTests {

    @Test("Given with Follow-up makes one follow-up item titled from What to do")
    func givenFollowUpTitle() throws {
        let fixture = try seed()
        let dina = CoreDataTestHelpers.seedStudent(
            in: fixture.context, firstName: "Dina", lastName: "Older", level: .adolescent
        )
        let dinaID = try #require(dina.id)
        let algebra = CoreDataTestHelpers.seedLesson(
            in: fixture.context, name: "Algebra", area: "Math", sequence: "Algebra"
        )
        let plan = PresentationFactory.makeDraft(lesson: algebra, students: [dina], context: fixture.context)
        plan.schedule(onDay: fixture.today)
        #expect(CoreDataTestHelpers.save(fixture.context))
        fixture.model.refresh(context: fixture.context, now: fixture.today)

        let given = fixture.model.given(
            for: plan, name: { _ in "Dina O" }, now: fixture.today, context: fixture.context
        )
        var answers = GivenAnswers(given.children)
        answers.setFollowUp(true, for: dinaID.uuidString)
        answers.followUpTitle = "Solve five equations"
        _ = try fixture.model.record(
            given, answers.recording(given.children, on: nil), now: fixture.today,
            context: fixture.context, saveCoordinator: SaveCoordinator()
        )

        let work = fixture.context.safeFetch(CDFetchRequest(CDWorkModel.self)).filter {
            !$0.isDeleted && $0.studentID == dinaID.uuidString
        }
        #expect(work.count == 1)
        #expect(work.first?.kind == .followUpAssignment)
        #expect(work.first?.title == "Solve five equations")
        #expect(work.first?.dueAt == nil)
    }
}
