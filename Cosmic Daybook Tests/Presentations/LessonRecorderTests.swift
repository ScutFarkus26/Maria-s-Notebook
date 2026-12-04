import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The one recorder (plan "Lessons essentials", step 1): outcomes, one save,
/// one undo, the next lesson queued undated, practice only when chosen.
@Suite("Lesson recorder")
@MainActor
struct LessonRecorderTests {
    private struct Fixture {
        let context: NSManagedObjectContext
        let coordinator: SaveCoordinator
        let lesson: CDLesson
        let next: CDLesson
        let ava: CDStudent
        let ben: CDStudent
        let cleo: CDStudent
        let plan: CDLessonAssignment
        let today: Date

        func id(_ student: CDStudent) throws -> UUID { try #require(student.id) }
    }

    private func makeFixture(absent: Bool = true) throws -> Fixture {
        let context = try CoreDataTestHelpers.makeContext()
        let coordinator = SaveCoordinator()
        coordinator.suppressAlerts = true
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Lines", area: "Geometry", sequence: "Lines")
        lesson.orderInSequence = 1
        lesson.practiceOverride = .yes
        let next = CoreDataTestHelpers.seedLesson(
            in: context, name: "Intersecting Lines", area: "Geometry", sequence: "Lines"
        )
        next.orderInSequence = 2
        let ava = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava")
        let ben = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ben")
        let cleo = CoreDataTestHelpers.seedStudent(in: context, firstName: "Cleo")
        let today = AppCalendar.startOfDay(Date())
        if absent {
            let record = CoreDataTestHelpers.seedAttendance(in: context, studentID: try #require(cleo.id), date: today)
            record.status = .absent
        }
        let plan = PresentationFactory.makeScheduled(
            lesson: lesson, students: [ava, ben, cleo], scheduledFor: today, context: context
        )
        try context.save()
        return Fixture(
            context: context, coordinator: coordinator, lesson: lesson, next: next,
            ava: ava, ben: ben, cleo: cleo, plan: plan, today: today
        )
    }

    private func plans(_ lesson: CDLesson, _ context: NSManagedObjectContext) throws -> [CDLessonAssignment] {
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(format: "lessonID == %@", try #require(lesson.id).uuidString)
        return context.safeFetch(request).filter { !$0.isDeleted }
    }

    private func works(_ context: NSManagedObjectContext) -> [CDWorkModel] {
        context.safeFetch(CDFetchRequest(CDWorkModel.self)).filter { !$0.isDeleted }
    }

    @Test("Defaults: everyone here had it, the absent child stays planned, no work, next lesson queued undated")
    func defaults() throws {
        let fixture = try makeFixture()
        let (receipt, _) = try LessonRecorder.give(
            fixture.plan, on: fixture.today, choices: .init(),
            context: fixture.context, saveCoordinator: fixture.coordinator
        )
        let ava = try fixture.id(fixture.ava)
        let ben = try fixture.id(fixture.ben)
        let cleo = try fixture.id(fixture.cleo)
        #expect(Set(receipt.recorded) == [ava, ben])
        #expect(receipt.absent == [cleo])
        #expect(fixture.plan.isPresented)
        #expect(Set(fixture.plan.resolvedStudentIDs) == [ava, ben])
        // Practice is never the default, even for a lesson whose rules ask for it.
        #expect(works(fixture.context).isEmpty)

        let waiting = try plans(fixture.lesson, fixture.context).filter { !$0.isPresented }
        #expect(waiting.count == 1)
        #expect(waiting.first?.resolvedStudentIDs == [cleo])
        #expect(waiting.first?.scheduledFor == nil)

        let next = try plans(fixture.next, fixture.context)
        #expect(next.count == 1)
        #expect(Set(next.first?.resolvedStudentIDs ?? []) == [ava, ben])
        #expect(next.first?.scheduledFor == nil)
        #expect(receipt.nextLessonQueued)
        #expect(!fixture.context.hasChanges)
    }

    @Test("Practising makes one practice item with no check-in; Not ready stays planned undated")
    func practisingAndNotReady() throws {
        let fixture = try makeFixture(absent: false)
        let ava = try fixture.id(fixture.ava)
        let ben = try fixture.id(fixture.ben)
        let cleo = try fixture.id(fixture.cleo)
        let choices = LessonRecorder.Choices(outcomes: [ava: .practising, cleo: .notReady])
        let (receipt, _) = try LessonRecorder.give(
            fixture.plan, on: fixture.today, choices: choices,
            context: fixture.context, saveCoordinator: fixture.coordinator
        )
        #expect(Set(receipt.recorded) == [ava, ben])
        #expect(receipt.practising == [ava])
        #expect(receipt.notReady == [cleo])
        let work = works(fixture.context)
        #expect(work.count == 1)
        #expect(work.first?.studentID == ava.uuidString)
        #expect(work.first?.dueAt == nil)
        #expect(fixture.context.safeFetch(CDFetchRequest(CDWorkCheckIn.self)).isEmpty)
        let waiting = try plans(fixture.lesson, fixture.context).filter { !$0.isPresented }
        #expect(waiting.first?.resolvedStudentIDs == [cleo])
        #expect(waiting.first?.scheduledFor == nil)
    }

    @Test("Mastered marks the child; a note becomes a quick note")
    func masteredAndNote() throws {
        let fixture = try makeFixture(absent: false)
        let ava = try fixture.id(fixture.ava)
        let choices = LessonRecorder.Choices(mastered: [ava], note: "  Drew three on her own. ")
        let (receipt, _) = try LessonRecorder.give(
            fixture.plan, on: fixture.today, choices: choices,
            context: fixture.context, saveCoordinator: fixture.coordinator
        )
        #expect(receipt.mastered == [ava])
        #expect(receipt.noteSaved)
        let rows = MasteryMarking.rows(of: ava, lessonID: try #require(fixture.lesson.id), in: fixture.context)
        #expect(MasteryMarking.isMastered(rows))
        let notes = fixture.context.safeFetch(CDFetchRequest(CDNote.self))
        #expect(notes.count == 1)
        #expect(notes.first?.body == "Drew three on her own.")
        #expect(notes.first.map { QuickNote.isWaiting($0) } == true)
    }

    @Test("Earlier practice: Done closes it, Still going leaves it open")
    func earlierPractice() throws {
        let fixture = try makeFixture(absent: false)
        let ava = try fixture.id(fixture.ava)
        let ben = try fixture.id(fixture.ben)
        let earlier = CoreDataTestHelpers.seedLesson(
            in: fixture.context, name: "Point", area: "Geometry", sequence: "Lines"
        )
        earlier.orderInSequence = 0
        let earlierID = try #require(earlier.id)
        let avaWork = CoreDataTestHelpers.seedWorkModel(in: fixture.context, studentID: ava, lessonID: earlierID)
        let benWork = CoreDataTestHelpers.seedWorkModel(in: fixture.context, studentID: ben, lessonID: earlierID)
        try fixture.context.save()
        let choices = LessonRecorder.Choices(earlierPractice: [avaWork.objectID: .done, benWork.objectID: .stillGoing])
        let (receipt, _) = try LessonRecorder.give(
            fixture.plan, on: fixture.today, choices: choices,
            context: fixture.context, saveCoordinator: fixture.coordinator
        )
        #expect(receipt.practiceAnswered == 2)
        #expect(avaWork.status == .done)
        #expect(benWork.status.isOpen)
    }

    @Test("Undo takes back the record, the queued next lesson, the work and the split")
    func undoTakesItAllBack() throws {
        let fixture = try makeFixture()
        let ava = try fixture.id(fixture.ava)
        let (_, undo) = try LessonRecorder.give(
            fixture.plan, on: fixture.today, choices: .init(outcomes: [ava: .practising]),
            context: fixture.context, saveCoordinator: fixture.coordinator
        )
        try LessonRecorder.undo(undo, context: fixture.context, saveCoordinator: fixture.coordinator)
        #expect(!fixture.plan.isPresented)
        #expect(fixture.plan.resolvedStudentIDs.count == 3)
        #expect(try plans(fixture.lesson, fixture.context).count == 1)
        #expect(try plans(fixture.next, fixture.context).isEmpty)
        #expect(works(fixture.context).isEmpty)
        #expect(fixture.context.safeFetch(CDFetchRequest(CDLessonPresentation.self)).isEmpty)
        #expect(!fixture.context.hasChanges)
    }

    @Test("Everyone absent is refused and nothing changes")
    func everyoneAbsent() throws {
        let fixture = try makeFixture()
        let ids = try [fixture.ava, fixture.ben, fixture.cleo].map(fixture.id)
        let choices = LessonRecorder.Choices(outcomes: Dictionary(uniqueKeysWithValues: ids.map { ($0, .absent) }))
        #expect(throws: LessonRecorder.RecordError.everyoneAbsent) {
            try LessonRecorder.give(
                fixture.plan, on: fixture.today, choices: choices,
                context: fixture.context, saveCoordinator: fixture.coordinator
            )
        }
        #expect(!fixture.plan.isPresented)
        #expect(!fixture.context.hasChanges)
    }
}
