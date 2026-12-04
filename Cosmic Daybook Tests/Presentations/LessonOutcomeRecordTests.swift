import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Plan "Lessons essentials", step 8 (schema 27): each child's outcome on her
/// row of the record, read as the ladder's floor; no check-in made by any
/// way of recording; the Practicing and Ready for assessment states no
/// longer written.
@Suite("Lesson outcome on the record (schema 27)")
@MainActor
struct LessonOutcomeRecordTests {

    private func rows(for lesson: CDLesson, in context: NSManagedObjectContext) throws -> [UUID: CDLessonPresentation] {
        let request = CDFetchRequest(CDLessonPresentation.self)
        request.predicate = NSPredicate(format: "lessonID == %@", try #require(lesson.id).uuidString)
        var byChild: [UUID: CDLessonPresentation] = [:]
        for row in context.safeFetch(request) where !row.isDeleted {
            if let id = UUID(uuidString: row.studentID) { byChild[id] = row }
        }
        return byChild
    }

    private func checkIns(_ context: NSManagedObjectContext) -> [CDWorkCheckIn] {
        context.safeFetch(CDFetchRequest(CDWorkCheckIn.self)).filter { !$0.isDeleted }
    }

    @Test("Given writes Had it and Practising on the children's rows; not ready and absent children get no row")
    func givenWritesOutcomes() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let coordinator = SaveCoordinator()
        coordinator.suppressAlerts = true
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Lines", area: "Geometry", sequence: "Lines")
        lesson.id = UUID()
        lesson.practiceOverride = .yes
        let children = ["Ava", "Ben", "Cleo", "Dov"].map {
            let child = CoreDataTestHelpers.seedStudent(in: context, firstName: $0)
            child.id = UUID()
            return child
        }
        let ids = try children.map { try #require($0.id) }
        let today = AppCalendar.startOfDay(Date())
        let plan = PresentationFactory.makeScheduled(
            lesson: lesson, students: children, scheduledFor: today, context: context
        )
        try context.save()

        var choices = LessonRecorder.Choices()
        choices.outcomes = [ids[0]: .hadIt, ids[1]: .practising, ids[2]: .notReady, ids[3]: .absent]
        _ = try LessonRecorder.give(plan, on: today, choices: choices, context: context, saveCoordinator: coordinator)

        let byChild = try rows(for: lesson, in: context)
        #expect(byChild[ids[0]]?.outcome == "hadIt")
        #expect(byChild[ids[1]]?.outcome == "practising")
        #expect(byChild[ids[1]]?.state == .presented, "Practising no longer writes the old Practicing state")
        #expect(byChild[ids[2]] == nil)
        #expect(byChild[ids[3]] == nil)
        #expect(checkIns(context).isEmpty, "the practice work gets no check-in")
    }

    @Test("Claude's record_presentation writes the outcome and makes no check-in for practice")
    func mcpPracticeMakesNoCheckIn() async throws {
        let stack = try CoreDataTestHelpers.makeInMemoryStack()
        let context = stack.viewContext
        let tools = MCPNotebookTools.makeTools(context: { context })
        let lesson = CoreDataTestHelpers.seedLesson(
            in: context, name: "Checkerboard", area: "Math", sequence: "Multiplication"
        )
        lesson.id = UUID()
        let ora = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ora", lastName: "Levi")
        ora.id = UUID()
        let etty = CoreDataTestHelpers.seedStudent(in: context, firstName: "Etty", lastName: "Klein")
        etty.id = UUID()
        CoreDataTestHelpers.save(context)

        let tool = try #require(tools.first { $0.name == "record_presentation" })
        _ = try await tool.handler([
            "lesson": .string("Checkerboard"),
            "student_names": .array([.string("Ora"), .string("Etty")]),
            "student_observations": .array([
                .object(["student": .string("Ora"), "observation": .string("Needs it again."),
                         "follow_up": .string("practice")])
            ])
        ])
        let byChild = try rows(for: lesson, in: context)
        #expect(byChild[try #require(ora.id)]?.outcome == "practising")
        #expect(byChild[try #require(etty.id)]?.outcome == "hadIt")
        let work = context.safeFetch(CDFetchRequest(CDWorkModel.self))
        #expect(work.count == 1)
        #expect(checkIns(context).isEmpty, "no check-in from Claude's filing since step 8")
    }

    @Test("A Practising outcome holds the Practicing floor; an older row with none reads as before")
    func practisingIsTheLadderFloor() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let lessonID = UUID().uuidString
        let (practising, hadIt, older, stored) = (UUID().uuidString, UUID().uuidString, UUID().uuidString,
                                                  UUID().uuidString)
        func row(_ child: String, outcome: String?, state: LessonPresentationState = .presented) {
            let row = CDLessonPresentation(context: context)
            row.studentID = child
            row.lessonID = lessonID
            row.state = state
            row.outcome = outcome
        }
        row(practising, outcome: "practising")
        row(hadIt, outcome: "hadIt")
        row(older, outcome: nil)
        row(stored, outcome: nil, state: .readyForAssessment)
        try context.save()

        let ladder = LadderEvidence(lessonIDs: [lessonID], works: [], in: context)
        #expect(ladder.storedState(lesson: lessonID, student: practising) == .practicing)
        #expect(ladder.storedState(lesson: lessonID, student: hadIt) == nil)
        #expect(ladder.storedState(lesson: lessonID, student: older) == nil)
        #expect(ladder.storedState(lesson: lessonID, student: stored) == .readyForAssessment, "old data still reads")
    }

    @Test("Practicing and Ready for assessment are written as Presented; Mastered and Presented as they are")
    func oldStatesNotWritten() throws {
        #expect(LessonPresentationState.practicing.written == .presented)
        #expect(LessonPresentationState.readyForAssessment.written == .presented)
        #expect(LessonPresentationState.presented.written == .presented)
        #expect(LessonPresentationState.proficient.written == .proficient)

        let context = try CoreDataTestHelpers.makeContext()
        let row = CDLessonPresentation(context: context)
        PresentationDetailViewModel.apply(.practicing, to: row)
        #expect(row.state == .presented)
        PresentationDetailViewModel.apply(.proficient, to: row)
        #expect(row.state == .proficient)
    }
}
