import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The Given sheet read like the old Up next record sheet: each child Had it
/// (the default), Not ready or Absent, and when she had it Practice,
/// Follow-up (either or both, Danny 2026-12-10) and Mastered, a follow-up
/// marked You set it or She chose; Everyone toggles; one "What to do"
/// line titling the follow-up work. Recorded, Practice makes one practice
/// item and Follow-up one follow-up item, each with no due date, no steps
/// and no check-in, and her row of the record says which.
@Suite("Given sheet: Practice and Follow-up")
@MainActor
struct GivenFollowUpTests {

    private let children = ["A", "B", "C", "D"].map {
        UpNextRecordChild(id: $0, name: "Child \($0)", checkFirst: nil, isAbsent: $0 == "D")
    }

    // MARK: - The sheet's answers

    @Test("Defaults: Had it, Absent from attendance, Practice and Follow-up off, no What to do asked")
    func defaults() {
        let answers = GivenAnswers(children)
        #expect(answers.outcome(of: children[0]) == .hadIt)
        #expect(answers.outcome(of: children[3]) == .absent)
        #expect(answers.practising.isEmpty)
        #expect(answers.followUp.isEmpty)
        #expect(!answers.anyoneFollowUp(children))
        let recording = answers.recording(children, on: nil)
        #expect(recording.outcomes["A"] == .hadIt)
        #expect(recording.outcomes["D"] == .absent)
        #expect(recording.followUpTitle.isEmpty)
    }

    @Test("Practice and Follow-up go together: a child may have both, and She chose goes with Follow-up")
    func both() {
        var answers = GivenAnswers(children)
        answers.setPractice(true, for: "A")
        answers.setFollowUp(true, for: "A")
        #expect(answers.practising == ["A"])
        #expect(answers.followUp == ["A"])
        answers.setChildChose(true, for: "A")
        var recording = answers.recording(children, on: nil)
        #expect(recording.outcomes["A"] == .practising)
        #expect(recording.alsoFollowUp == ["A"])
        #expect(recording.childChose == ["A"])

        answers.setFollowUp(false, for: "A")
        #expect(answers.practising == ["A"])
        #expect(answers.childChose.isEmpty, "off forgets whether she chose it")
        recording = answers.recording(children, on: nil)
        #expect(recording.alsoFollowUp.isEmpty)
        #expect(recording.childChose.isEmpty)
    }

    @Test("Everyone's Practice and Follow-up cover the children who had it, and go together")
    func everyoneToggles() {
        var answers = GivenAnswers(children)
        answers.outcomes["C"] = .notReady
        answers.setEveryoneFollowUp(true, children)
        #expect(answers.followUp == ["A", "B"], "not the Not ready or Absent children")
        #expect(answers.everyoneFollowUp(children))
        #expect(answers.anyoneFollowUp(children))

        answers.setEveryonePractising(true, children)
        #expect(answers.practising == ["A", "B"])
        #expect(answers.followUp == ["A", "B"])
        #expect(answers.everyoneFollowUp(children))

        answers.setEveryonePractising(false, children)
        #expect(answers.practising.isEmpty)
    }

    @Test("Follow-up counts only while she had it; the What to do line goes with it")
    func whatToDo() {
        var answers = GivenAnswers(children)
        answers.followUpTitle = "  Write five sentences  "
        #expect(answers.recording(children, on: nil).followUpTitle.isEmpty, "nobody has Follow-up yet")

        answers.setFollowUp(true, for: "B")
        answers.setPractice(true, for: "A")
        var recording = answers.recording(children, on: nil)
        #expect(recording.outcomes["A"] == .practising)
        #expect(recording.outcomes["B"] == .followUp)
        #expect(recording.outcomes["C"] == .hadIt)
        #expect(recording.followUpTitle == "Write five sentences")

        // Not ready after all: her Follow-up no longer counts, and nobody's is asked about.
        answers.outcomes["B"] = .notReady
        #expect(!answers.anyoneFollowUp(children))
        recording = answers.recording(children, on: nil)
        #expect(recording.outcomes["B"] == .notReady)
        #expect(recording.followUpTitle.isEmpty)
    }

    @Test("A big group's line counts Practice and Follow-up; those children are exceptions")
    func bigGroup() {
        let many = (0..<10).map {
            UpNextRecordChild(id: "K\($0)", name: "Child \($0)", checkFirst: nil, isAbsent: false)
        }
        var answers = GivenAnswers(many)
        #expect(answers.bigGroupLine(many) == "Everyone took part · 10 here")
        answers.setPractice(true, for: "K1")
        answers.setFollowUp(true, for: "K2")
        answers.setFollowUp(true, for: "K3")
        #expect(answers.bigGroupLine(many) == "Everyone took part · 10 here · 1 practice, 2 follow-up")
        #expect(answers.isMarked(many[2]))
        #expect(!answers.isMarked(many[4]))
    }

    @Test("Switching to a day she was absent takes her Follow-up off")
    func switchDayClearsFollowUp() {
        var awayThen = UpNextRecordChild(id: "B", name: "Away then", checkFirst: nil, isAbsent: false)
        awayThen.isAbsentOnOtherDay = true
        var answers = GivenAnswers([awayThen])
        answers.setFollowUp(true, for: "B")
        answers.switchDay(toOther: true, [awayThen])
        #expect(answers.followUp.isEmpty)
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

    private func outcomes(_ fixture: Fixture) throws -> [UUID: String?] {
        let request = CDFetchRequest(CDLessonPresentation.self)
        request.predicate = NSPredicate(format: "lessonID == %@", try #require(fixture.lesson.id).uuidString)
        var byChild: [UUID: String?] = [:]
        for row in fixture.context.safeFetch(request) where !row.isDeleted {
            if let id = UUID(uuidString: row.studentID) { byChild[id] = row.outcome }
        }
        return byChild
    }

    @Test("Practice and Follow-up make one item each, titled apart, with no due date, steps or check-in")
    func oneItemEach() throws {
        let fixture = try makeFixture()
        let (ava, ben, cleo) = (fixture.ids[0], fixture.ids[1], fixture.ids[2])
        var choices = LessonRecorder.Choices(outcomes: [ava: .practising, ben: .followUp, cleo: .hadIt])
        choices.followUpTitle = "Draw three kinds of lines"
        let (receipt, _) = try LessonRecorder.give(
            fixture.plan, on: fixture.today, choices: choices,
            context: fixture.context, saveCoordinator: fixture.coordinator
        )
        #expect(Set(receipt.recorded) == [ava, ben, cleo])
        #expect(receipt.practising == [ava])
        #expect(receipt.followUp == [ben])
        #expect(receipt.workCreated == 2)

        let made = works(fixture.context)
        #expect(made.count == 2)
        let practice = try #require(made.first { $0.studentID == ava.uuidString })
        #expect(practice.kind == .practiceLesson)
        #expect(practice.title == "Practice: Lines")
        let followUp = try #require(made.first { $0.studentID == ben.uuidString })
        #expect(followUp.kind == .followUpAssignment)
        #expect(followUp.title == "Draw three kinds of lines")
        for work in made {
            #expect(work.dueAt == nil)
            #expect((work.steps?.count ?? 0) == 0)
        }
        #expect(fixture.context.safeFetch(CDFetchRequest(CDWorkCheckIn.self)).isEmpty)

        let stored = try outcomes(fixture)
        #expect(stored[ava] == "practising")
        #expect(stored[ben] == "followUp")
        #expect(stored[cleo] == "hadIt")
    }

    @Test("Practice and Follow-up both make two items; her record says Practising; She chose marks hers")
    func bothRecorded() throws {
        let fixture = try makeFixture()
        let (ava, ben) = (fixture.ids[0], fixture.ids[1])
        var choices = LessonRecorder.Choices(outcomes: [ava: .practising, ben: .followUp])
        choices.alsoFollowUp = [ava]
        choices.childChose = [ava]
        let (receipt, _) = try LessonRecorder.give(
            fixture.plan, on: fixture.today, choices: choices,
            context: fixture.context, saveCoordinator: fixture.coordinator
        )
        #expect(receipt.workCreated == 3)
        #expect(Set(receipt.followUp) == [ava, ben])
        let avas = works(fixture.context).filter { $0.studentID == ava.uuidString }
        #expect(Set(avas.compactMap(\.kind)) == [.practiceLesson, .followUpAssignment])
        let avaFollowUp = try #require(avas.first { $0.kind == .followUpAssignment })
        #expect(avaFollowUp.sourceContextType == .childChoice)
        #expect(avas.first { $0.kind == .practiceLesson }?.sourceContextType == nil)
        let bens = works(fixture.context).first { $0.studentID == ben.uuidString }
        #expect(bens?.sourceContextType == nil, "you set it")
        #expect(try outcomes(fixture)[ava] == "practising")
        #expect(WorkSourceContextType(rawValue: "childChoice") == .childChoice)
        #expect(PracticeAnswer.stillGoing.title == "Keep practicing")
    }

    @Test("Follow-up with no What to do is called Follow up: <lesson>")
    func defaultFollowUpTitle() throws {
        let fixture = try makeFixture()
        let ben = fixture.ids[1]
        _ = try LessonRecorder.give(
            fixture.plan, on: fixture.today, choices: .init(outcomes: [ben: .followUp]),
            context: fixture.context, saveCoordinator: fixture.coordinator
        )
        let made = works(fixture.context)
        #expect(made.count == 1)
        #expect(made.first?.title == "Follow up: Lines")
        #expect(made.first?.kind == .followUpAssignment)
    }

    @Test("A Follow-up outcome holds the ladder's Practicing floor, as Practising does")
    func followUpHoldsTheFloor() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let lessonID = UUID().uuidString
        let child = UUID().uuidString
        let row = CDLessonPresentation(context: context)
        row.studentID = child
        row.lessonID = lessonID
        row.outcome = LessonOutcome.followUp.rawValue
        try context.save()
        #expect(row.floorState == .practicing)
        let ladder = LadderEvidence(lessonIDs: [lessonID], works: [], in: context)
        #expect(ladder.storedState(lesson: lessonID, student: child) == .practicing)
        #expect(LessonOutcome.followUp.isRecorded)
        #expect(LessonOutcome.followUp.title == "Follow-up")
        #expect(LessonOutcome(rawValue: "followUp") == .followUp)
    }
}
