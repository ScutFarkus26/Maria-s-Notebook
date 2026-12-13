import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// "Why not?" on Up next's own plan (plan "Giving a lesson", step 4): the
/// model takes a Not ready child off its plan before the record is written,
/// and her reason still does what it says. More practice then holds her on
/// the ready check until it's done.
extension UpNextTodayModelTests {

    @Test("Why not ready works on Up next's own plan, and More practice holds the retry")
    func notReadyReasonsOnOwnPlan() throws {
        let fixture = try seed()
        fixture.model.refresh(context: fixture.context, now: fixture.today)
        let card = try #require(fixture.model.cards.first)
        let plan = try #require(fixture.model.plan(for: card, in: fixture.context))
        let children = plan.resolvedStudentIDs
        try #require(children.count >= 3)
        let (took, practice, support) = (children[0], children[1], children[2])

        let given = fixture.model.given(
            for: plan, name: { $0.uuidString }, now: fixture.today, context: fixture.context
        )
        var answers = GivenAnswers(given.children)
        answers.outcomes[practice.uuidString] = .notReady
        answers.notReadyWhy[practice.uuidString] = .morePractice
        answers.outcomes[support.uuidString] = .notReady
        answers.notReadyWhy[support.uuidString] = .moreSupport
        answers.childNotes[support.uuidString] = "Needs the box again"
        _ = try fixture.model.record(
            given, answers.recording(given.children, on: nil), now: fixture.today,
            context: fixture.context, saveCoordinator: SaveCoordinator()
        )

        let work = fixture.context.safeFetch(CDFetchRequest(CDWorkModel.self)).filter { !$0.isDeleted }
        let held = try #require(work.first { $0.studentID == practice.uuidString })
        #expect(held.isNeededFirst)
        #expect(held.lessonID == plan.lessonID)
        #expect(!work.contains { $0.studentID == took.uuidString && $0.isNeededFirst })

        let open = fixture.context.safeFetch(CDFetchRequest(CDLessonAssignment.self))
            .filter { !$0.isDeleted && !$0.isPresented && $0.lessonID == plan.lessonID }
        let supportPlan = try #require(open.first { $0.resolvedStudentIDs == [support] })
        let expected = LessonRecorder.supportDay(after: fixture.today, context: fixture.context)
        #expect(supportPlan.scheduledFor.map(AppCalendar.startOfDay) == expected)
        let notes = fixture.context.safeFetch(CDFetchRequest(CDNote.self)).filter { !$0.isDeleted }
        #expect(notes.contains { $0.body.contains("Needs the box again") })

        let ledger = fixture.model.ledger.withRecords(in: fixture.context)
        #expect(ledger.notReadyWhy(for: practice.uuidString)[card.pick.lessonID.uppercased()]?.reason == .morePractice)

        // Trying the lesson again: she is Not yet until the practice is done.
        let lesson = try #require(plan.lesson)
        let check = LessonReadyCheck.load(
            lesson: lesson, childIDs: [practice, took], names: { $0.uuidString },
            lessons: fixture.fractions, context: fixture.context
        )
        #expect(check.children.first { $0.id == practice.uuidString }?.readiness(exempt: false) == .notYet)
    }
}
