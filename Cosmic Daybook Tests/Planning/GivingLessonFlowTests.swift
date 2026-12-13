// GivingLessonFlowTests.swift
// The "How did it go?" sheet's newer answers (plan "Giving a lesson",
// step 4): the answers model, and what the recorder writes for Shaky, each
// child's own work line, Needed first, Follow-up together, a note about one
// child, why she wasn't ready, and someone who joined.

import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

@Suite("Giving a lesson: How did it go?")
@MainActor
struct GivingLessonFlowTests {

    private static let ids = (0..<3).map { _ in UUID() }
    private var children: [UpNextRecordChild] {
        Self.ids.enumerated().map {
            UpNextRecordChild(id: $0.element.uuidString, name: "Child \($0.offset)", checkFirst: nil, isAbsent: false)
        }
    }

    // MARK: - The answers

    @Test("A new follow-up starts as She chose")
    func followUpDefaultsToSheChose() {
        var answers = GivenAnswers(children)
        let id = children[0].id
        answers.setFollowUp(true, for: id)
        #expect(answers.childChose == [id])
        answers.setChildChose(false, for: id)
        answers.setFollowUp(true, for: id)
        #expect(answers.childChose.isEmpty, "turning it on again keeps You set it")
    }

    @Test("The flow carries Shaky, each child's lines, Needed first, notes and why not")
    func flowMapping() throws {
        var answers = GivenAnswers(children)
        let (ava, ben, cleo) = (children[0].id, children[1].id, children[2].id)
        answers.understanding[ava] = .shaky
        answers.setPractice(true, for: ava)
        answers.practiceTitles[ava] = "  Ten bead bars  "
        answers.neededFirstPractice.insert(ava)
        answers.setFollowUp(true, for: ben)
        answers.followUpTitles[ben] = "Write it up"
        answers.together.insert(ben)
        answers.childNotes[ava] = "Counted on her fingers"
        answers.outcomes[cleo] = .notReady
        answers.notReadyWhy[cleo] = .moreSupport
        answers.understanding[cleo] = .shaky

        let flow = answers.recording(children, on: nil).flow
        let (idA, idB, idC) = (Self.ids[0], Self.ids[1], Self.ids[2])
        #expect(flow.understanding == [idA: .shaky, idB: .gotIt], "Got it too; not for a child who wasn't ready")
        #expect(flow.practiceTitles[idA] == "Ten bead bars")
        #expect(flow.neededFirstPractice == [idA])
        #expect(flow.followUpTitles[idB] == "Write it up")
        #expect(flow.together.isEmpty, "one child can't follow up together")
        #expect(flow.childNotes[idA] == "Counted on her fingers")
        #expect(flow.notReadyWhy == [idC: .moreSupport])
    }

    @Test("Follow-up together needs two children with a follow-up")
    func togetherNeedsTwo() {
        var answers = GivenAnswers(children)
        let (ava, ben) = (children[0].id, children[1].id)
        answers.setFollowUp(true, for: ava)
        #expect(!answers.canFollowUpTogether(children))
        answers.setFollowUp(true, for: ben)
        #expect(answers.canFollowUpTogether(children))
        answers.together = [ava, ben]
        #expect(answers.recording(children, on: nil).flow.together == [Self.ids[0], Self.ids[1]])
        answers.setFollowUp(false, for: ben)
        #expect(answers.together == [ava])
    }

    // MARK: - Recording

    private struct Fixture {
        let context: NSManagedObjectContext
        let coordinator: SaveCoordinator
        let lesson: CDLesson
        let ids: [UUID]
        let plan: CDLessonAssignment
        let today: Date
    }

    private func makeFixture() throws -> Fixture {
        let context = try CoreDataTestHelpers.makeContext()
        let coordinator = SaveCoordinator()
        coordinator.suppressAlerts = true
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Lines", area: "Geometry", sequence: "Lines")
        lesson.orderInSequence = 1
        let students = ["Ava", "Ben", "Cleo"].map { CoreDataTestHelpers.seedStudent(in: context, firstName: $0) }
        let today = AppCalendar.startOfDay(Date())
        let plan = PresentationFactory.makeScheduled(
            lesson: lesson, students: students, scheduledFor: today, context: context
        )
        try context.save()
        return Fixture(
            context: context, coordinator: coordinator, lesson: lesson,
            ids: try students.map { try #require($0.id) }, plan: plan, today: today
        )
    }

    private func works(_ context: NSManagedObjectContext) -> [CDWorkModel] {
        context.safeFetch(CDFetchRequest(CDWorkModel.self)).filter { !$0.isDeleted }
    }

    @Test("Each child's own line, Needed first, together, Shaky and her own note are written")
    func recordsTheAnswers() throws {
        let fixture = try makeFixture()
        let (ava, ben, cleo) = (fixture.ids[0], fixture.ids[1], fixture.ids[2])
        var choices = LessonRecorder.Choices(outcomes: [ava: .practising, ben: .followUp, cleo: .followUp])
        choices.flow.practiceTitles[ava] = "Draw ten lines"
        choices.flow.neededFirstPractice = [ava]
        choices.flow.followUpTitles[ben] = "Find lines in the room"
        choices.flow.together = [ben, cleo]
        choices.flow.understanding[ava] = .shaky
        choices.flow.childNotes[ben] = "Used the ruler well"
        try LessonRecorder.give(
            fixture.plan, on: fixture.today, choices: choices,
            context: fixture.context, saveCoordinator: fixture.coordinator
        )

        let made = works(fixture.context)
        let practice = try #require(made.first { $0.studentID == ava.uuidString })
        #expect(practice.title == "Draw ten lines")
        #expect(practice.isNeededFirst)
        let bens = try #require(made.first { $0.studentID == ben.uuidString })
        let cleos = try #require(made.first { $0.studentID == cleo.uuidString })
        #expect(bens.title == "Find lines in the room")
        #expect(cleos.title == "Follow up: Lines", "a blank line keeps the usual title")
        #expect(!bens.isNeededFirst)
        #expect(bens.assignmentID != nil && bens.assignmentID == cleos.assignmentID)

        let lessonID = try #require(fixture.lesson.id).uuidString.uppercased()
        let ledger = UpNextLedger.synced.withRecords(in: fixture.context)
        #expect(ledger.shaky(for: ava.uuidString)[lessonID] != nil)
        #expect(ledger.shaky(for: ben.uuidString).isEmpty)

        let notes = fixture.context.safeFetch(CDFetchRequest(CDNote.self)).filter { !$0.isDeleted }
        #expect(notes.contains { $0.body == "Used the ruler well" })
    }

    @Test("More practice makes Needed first practice; More support plans it two school days on")
    func notReadyReasons() throws {
        let fixture = try makeFixture()
        let (ava, ben, cleo) = (fixture.ids[0], fixture.ids[1], fixture.ids[2])
        var choices = LessonRecorder.Choices(outcomes: [ava: .hadIt, ben: .notReady, cleo: .notReady])
        choices.flow.notReadyWhy = [ben: .morePractice, cleo: .moreSupport]
        try LessonRecorder.give(
            fixture.plan, on: fixture.today, choices: choices,
            context: fixture.context, saveCoordinator: fixture.coordinator
        )

        let practice = try #require(works(fixture.context).first { $0.studentID == ben.uuidString })
        #expect(practice.kind == .practiceLesson)
        #expect(practice.isNeededFirst)
        #expect(practice.status.isOpen)

        let request = CDFetchRequest(CDLessonAssignment.self)
        let plans = fixture.context.safeFetch(request).filter { !$0.isDeleted && !$0.isPresented }
        let cleosPlan = try #require(plans.first { $0.resolvedStudentIDs == [cleo] })
        let expected = LessonRecorder.supportDay(after: fixture.today, context: fixture.context)
        #expect(cleosPlan.scheduledFor.map(AppCalendar.startOfDay) == expected)
        #expect(expected > fixture.today)
        let bensPlan = try #require(plans.first { $0.resolvedStudentIDs == [ben] })
        #expect(bensPlan.scheduledFor == nil, "More practice keeps her undated")

        let ledger = UpNextLedger.synced.withRecords(in: fixture.context)
        let lessonID = try #require(fixture.lesson.id).uuidString.uppercased()
        #expect(ledger.notReadyWhy(for: ben.uuidString)[lessonID]?.reason == .morePractice)
        #expect(ledger.notReadyWhy(for: cleo.uuidString)[lessonID]?.reason == .moreSupport)
    }

    @Test("Someone who joined is added and recorded; a child who has left isn't")
    func joined() throws {
        let fixture = try makeFixture()
        let dina = CoreDataTestHelpers.seedStudent(in: fixture.context, firstName: "Dina")
        let gone = CoreDataTestHelpers.seedStudent(
            in: fixture.context, firstName: "Gone", enrollmentStatus: .withdrawn
        )
        try fixture.context.save()
        let (dinaID, goneID) = (try #require(dina.id), try #require(gone.id))
        var choices = LessonRecorder.Choices()
        choices.flow.joined = [dinaID, goneID]
        let (receipt, _) = try LessonRecorder.give(
            fixture.plan, on: fixture.today, choices: choices,
            context: fixture.context, saveCoordinator: fixture.coordinator
        )
        #expect(receipt.recorded.contains(dinaID))
        #expect(!receipt.recorded.contains(goneID))
        #expect(fixture.plan.resolvedStudentIDs.contains(dinaID))
    }
}
