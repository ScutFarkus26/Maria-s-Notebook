import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Given on Today's one lesson list (plan "One lesson list on Today"): the
/// record sheet works on any planned lesson. An absent child is neither
/// recorded nor marked Not ready and stays planned; a lesson outside the line
/// gets no ledger marks; the note is a quick note; File › Quick Note on the
/// Lesson finds the lesson just given.
extension UpNextTodayModelTests {

    private func allChoices(_ given: UpNextGiven, _ choice: UpNextRecordChoice) -> [String: UpNextRecordChoice] {
        Dictionary(uniqueKeysWithValues: given.children.map { ($0.id, choice) })
    }

    @Test("An absent child on Given is not recorded, not marked Not ready, and stays planned")
    func absentStaysPlanned() throws {
        let fixture = try seed()
        let ava = try #require(fixture.children[0].id)
        // The morning write ran before attendance marked her absent.
        fixture.model.refresh(context: fixture.context, now: fixture.today)
        let card = try #require(fixture.model.cards.first)
        let plan = try #require(fixture.model.plan(for: card, in: fixture.context))
        #expect(plan.resolvedStudentIDs.contains(ava))
        CoreDataTestHelpers.seedAttendance(in: fixture.context, studentID: ava, date: fixture.today).status = .absent
        #expect(CoreDataTestHelpers.save(fixture.context))

        let given = fixture.model.given(for: plan, name: { $0.uuidString }, now: fixture.today, context: fixture.context)
        #expect(given.children.first { $0.id == ava.uuidString }?.isAbsent == true)
        // Even a Not ready choice for her is ignored: she is absent.
        var choices = allChoices(given, .nothing)
        choices[ava.uuidString] = .notReady
        let line = try fixture.model.record(
            given, UpNextRecording(choices: choices), now: fixture.today,
            context: fixture.context, saveCoordinator: SaveCoordinator()
        )

        #expect(plan.isPresented)
        #expect(!plan.resolvedStudentIDs.contains(ava))
        let open = fixture.context.safeFetch(CDFetchRequest(CDLessonAssignment.self)).filter { !$0.isPresented }
        #expect(open.contains { $0.lessonID == plan.lessonID && $0.resolvedStudentIDs == [ava] })
        #expect(fixture.model.ledger.notReady(for: ava.uuidString)[card.pick.lessonID] == nil)
        #expect(line.contains("absent and stays planned"))
    }

    @Test("Everyone absent: nothing is recorded and the plan stays")
    func everyoneAbsent() throws {
        let fixture = try seed()
        fixture.model.refresh(context: fixture.context, now: fixture.today)
        let card = try #require(fixture.model.cards.first)
        let plan = try #require(fixture.model.plan(for: card, in: fixture.context))
        for child in plan.resolvedStudentIDs {
            CoreDataTestHelpers.seedAttendance(in: fixture.context, studentID: child, date: fixture.today).status = .absent
        }
        #expect(CoreDataTestHelpers.save(fixture.context))
        let given = fixture.model.given(for: plan, name: { $0.uuidString }, now: fixture.today, context: fixture.context)

        #expect(throws: UpNextTodayModel.ActionError.everyoneAbsent) {
            try fixture.model.record(
                given, UpNextRecording(choices: allChoices(given, .practice)), now: fixture.today,
                context: fixture.context, saveCoordinator: SaveCoordinator()
            )
        }
        #expect(!plan.isPresented)
    }

    @Test("Given on a lesson outside the line records it, with no ledger marks, and the note is a quick note")
    func outsideTheLine() throws {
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
        LessonQuickNoteTarget.shared.lastGivenID = nil
        defer { LessonQuickNoteTarget.shared.lastGivenID = nil }

        let given = fixture.model.given(for: plan, name: { _ in "Dina O" }, now: fixture.today, context: fixture.context)
        #expect(given.card == nil)
        #expect(given.header == nil)
        var choices = allChoices(given, .notReady)
        choices[dinaID.uuidString] = .nothing
        let line = try fixture.model.record(
            given, UpNextRecording(choices: choices, note: "  Solved two on her own. "), now: fixture.today,
            context: fixture.context, saveCoordinator: SaveCoordinator()
        )

        #expect(plan.isPresented)
        #expect(line == "Algebra recorded for 1 child.")
        #expect(fixture.model.ledger.notReady(for: dinaID.uuidString).isEmpty)
        #expect(LessonQuickNoteTarget.shared.lastGivenID == plan.id)
        let notes = fixture.context.safeFetch(CDFetchRequest(CDNote.self))
        let note = try #require(notes.first)
        #expect(notes.count == 1)
        #expect(note.body == "Solved two on her own.")
        #expect(QuickNote.isWaiting(note))
        #expect(note.lessonAssignment === plan)
    }

    @Test("Not ready on a lesson outside the line keeps her planned and recorded nothing for her")
    func outsideTheLineNotReady() throws {
        let fixture = try seed()
        let older = ["Dina", "Ella"].map {
            CoreDataTestHelpers.seedStudent(in: fixture.context, firstName: $0, lastName: "Older", level: .adolescent)
        }
        let ella = try #require(older[1].id)
        let algebra = CoreDataTestHelpers.seedLesson(
            in: fixture.context, name: "Algebra", area: "Math", sequence: "Algebra"
        )
        let plan = PresentationFactory.makeDraft(lesson: algebra, students: older, context: fixture.context)
        plan.schedule(onDay: fixture.today)
        #expect(CoreDataTestHelpers.save(fixture.context))
        fixture.model.refresh(context: fixture.context, now: fixture.today)

        let given = fixture.model.given(for: plan, name: { $0.uuidString }, now: fixture.today, context: fixture.context)
        var choices = allChoices(given, .practice)
        choices[ella.uuidString] = .notReady
        let line = try fixture.model.record(
            given, UpNextRecording(choices: choices), now: fixture.today,
            context: fixture.context, saveCoordinator: SaveCoordinator()
        )

        #expect(plan.isPresented)
        #expect(!plan.resolvedStudentIDs.contains(ella))
        let open = fixture.context.safeFetch(CDFetchRequest(CDLessonAssignment.self)).filter { !$0.isPresented }
        #expect(open.contains { $0.lessonID == plan.lessonID && $0.resolvedStudentIDs == [ella] })
        #expect(line.contains("not ready: still planned for it"))
    }
}
