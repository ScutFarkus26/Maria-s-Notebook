import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The student page reads only her presentations not yet given
/// (`StudentDetailViewModel.loadData`, students essentials item 6). It used to
/// fetch every presentation in the notebook as an object, given ones and
/// classmates' included, and keep hers.
@Suite("Student page load scope")
@MainActor
struct StudentDetailLoadScopeTests {

    private struct Seeded {
        let context: NSManagedObjectContext
        let ada: UUID
        let hersOpen: Set<UUID>
    }

    /// Ada with two plans not yet given and one lesson given, beside `others`
    /// classmates who each have a plan and a given lesson of their own. One
    /// plan is shared with a classmate.
    private func seed(others: Int) throws -> Seeded {
        let context = try CoreDataTestHelpers.makeContext()
        let ada = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada", lastName: "Marsh")
        let adaID = try #require(ada.id)
        let fractions = CoreDataTestHelpers.seedLesson(in: context, name: "Fractions")
        let flower = CoreDataTestHelpers.seedLesson(in: context, name: "Parts of the Flower", area: "Biology")
        let given = CoreDataTestHelpers.seedLesson(in: context, name: "Bead Chains")
        let classmate = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ben", lastName: "Ross")

        let plan = PresentationFactory.makeScheduled(
            lesson: fractions, students: [ada], scheduledFor: Date(), context: context
        )
        let shared = PresentationFactory.makeDraft(lesson: flower, students: [ada, classmate], context: context)
        _ = PresentationFactory.makePresented(lesson: given, students: [ada], context: context)

        for index in 0..<others {
            let child = CoreDataTestHelpers.seedStudent(in: context, firstName: "Child\(index)")
            let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Theirs \(index)")
            _ = PresentationFactory.makeDraft(lesson: lesson, students: [child], context: context)
            _ = PresentationFactory.makePresented(lesson: lesson, students: [child], context: context)
        }
        #expect(CoreDataTestHelpers.save(context))
        return Seeded(
            context: context, ada: adaID,
            hersOpen: Set([try #require(plan.id), try #require(shared.id)])
        )
    }

    @Test("Only her presentations not yet given leave the store")
    func onlyHersAreRead() throws {
        let seeded = try seed(others: 20)
        let context = seeded.context
        context.reset()

        let read = StudentAssignmentsFetch.assignments(
            of: seeded.ada,
            matching: NSPredicate(format: "stateRaw != %@", LessonAssignmentState.presented.rawValue),
            in: context
        )
        #expect(Set(read.compactMap(\.id)) == seeded.hersOpen)
        let registered = context.registeredObjects.compactMap { $0 as? CDLessonAssignment }
        #expect(registered.count == 2)
        #expect(registered.allSatisfy { $0.resolvedStudentIDs.contains(seeded.ada) && !$0.isPresented })
    }

    @Test("The page's next lessons and lessons are hers, with or without unsaved changes")
    func pageListsAreHers() throws {
        let seeded = try seed(others: 5)
        let context = seeded.context
        context.reset()
        let ada = try #require(context.object(CDStudent.self, id: seeded.ada))

        let model = StudentDetailViewModel(student: ada)
        model.loadData(viewContext: context, readsUpNext: false)
        #expect(Set(model.nextLessonsForStudent.map(\.id)) == seeded.hersOpen)
        #expect(Set(model.lessonsByID.values.map(\.name)) == ["Fractions", "Parts of the Flower"])

        // An unsaved plan is seen too: the dictionary read can't, so the
        // object path takes over.
        let pending = PresentationFactory.makeDraft(lessonID: UUID(), studentIDs: [seeded.ada], context: context)
        #expect(context.hasChanges)
        model.loadData(viewContext: context, readsUpNext: false)
        #expect(Set(model.nextLessonsForStudent.map(\.id)) == seeded.hersOpen.union([try #require(pending.id)]))
    }

    @Test("Work from a lesson she was given still shows that lesson's name")
    func workLessonsReachGivenLessons() throws {
        let seeded = try seed(others: 2)
        let context = seeded.context
        let ada = try #require(context.object(CDStudent.self, id: seeded.ada))
        let given = try #require(context.safeFetch(CDFetchRequest(CDLesson.self)).first { $0.name == "Bead Chains" })
        let work = CoreDataTestHelpers.seedWorkModel(
            in: context, title: "", studentID: seeded.ada, lessonID: try #require(given.id)
        )

        let model = StudentDetailViewModel(student: ada)
        model.loadData(viewContext: context, readsUpNext: false)
        #expect(model.lessonsByID[try #require(given.id)] == nil)
        let names = model.lessonsForWork([work], viewContext: context)
        #expect(names.count == 1)
        #expect(names[try #require(given.id)]?.name == "Bead Chains")
    }
}
