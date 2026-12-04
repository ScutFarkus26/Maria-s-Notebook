import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The recorder's Undo after a Given that touches everything it can: a
/// split for a child not ready, practice, a mastery mark, earlier practice
/// closed, a note. Afterwards every entity has the rows it had before.
@Suite("Lesson recorder: undo after everything")
@MainActor
struct LessonRecorderUndoTests {

    /// Rows per entity, every entity in the model.
    private func counts(_ context: NSManagedObjectContext) throws -> [String: Int] {
        let model = try #require(context.persistentStoreCoordinator?.managedObjectModel)
        var counts: [String: Int] = [:]
        for entity in model.entities where !entity.isAbstract {
            guard let name = entity.name else { continue }
            let request = NSFetchRequest<NSFetchRequestResult>(entityName: name)
            request.includesSubentities = false
            counts[name] = try context.count(for: request)
        }
        return counts
    }

    @Test("Undo puts every row back: split, practice, mastery, earlier practice, note")
    func undoAfterEverything() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let coordinator = SaveCoordinator()
        coordinator.suppressAlerts = true
        let point = CoreDataTestHelpers.seedLesson(in: context, name: "Point", area: "Geometry", sequence: "Lines")
        point.orderInSequence = 0
        let lines = CoreDataTestHelpers.seedLesson(in: context, name: "Lines", area: "Geometry", sequence: "Lines")
        lines.orderInSequence = 1
        let rays = CoreDataTestHelpers.seedLesson(in: context, name: "Rays", area: "Geometry", sequence: "Lines")
        rays.orderInSequence = 2
        let ava = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava")
        let ben = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ben")
        let cleo = CoreDataTestHelpers.seedStudent(in: context, firstName: "Cleo")
        let avaID = try #require(ava.id)
        let benID = try #require(ben.id)
        let cleoID = try #require(cleo.id)
        let earlier = CoreDataTestHelpers.seedWorkModel(
            in: context, studentID: avaID, lessonID: try #require(point.id)
        )
        let today = AppCalendar.startOfDay(Date())
        let plan = PresentationFactory.makeScheduled(
            lesson: lines, students: [ava, ben, cleo], scheduledFor: today, context: context
        )
        try context.save()
        let before = try counts(context)

        var choices = LessonRecorder.Choices(
            outcomes: [avaID: .practising, benID: .hadIt, cleoID: .notReady],
            mastered: [benID],
            earlierPractice: [earlier.objectID: .done],
            note: "Good focus."
        )
        choices.skipping = []
        let (receipt, undo) = try LessonRecorder.give(
            plan, on: today, choices: choices, context: context, saveCoordinator: coordinator
        )
        #expect(receipt.notReady == [cleoID])
        #expect(receipt.mastered == [benID])
        #expect(receipt.practiceAnswered == 1)
        #expect(receipt.noteSaved)
        #expect(!earlier.status.isOpen)

        try LessonRecorder.undo(undo, context: context, saveCoordinator: coordinator)
        #expect(try counts(context) == before)
        #expect(!plan.isPresented)
        #expect(Set(plan.resolvedStudentIDs) == [avaID, benID, cleoID])
        #expect(earlier.status.isOpen)
        #expect(!context.hasChanges)
    }
}
