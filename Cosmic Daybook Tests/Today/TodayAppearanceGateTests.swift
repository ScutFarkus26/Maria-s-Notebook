import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Returning to Today used to rebuild the ready queue every time. It is now
/// kept until something it reads moves. These pin that a return with nothing
/// changed doesn't rebuild it, that an input change still does, and that the
/// kept queue always equals what the old unconditional path builds.
///
/// The queue is published once its record read, off the main thread, comes
/// back, so each comparison of it waits for that first (`readyForNextSettled`).
/// Every check that nothing was rebuilt runs in the same main-actor turn as
/// the appearances before it: while a test waits, the parallel suite's other
/// tests can move process-wide inputs (the school-day version, the import
/// signal), which would rebuild for reasons that have nothing to do with it.
@Suite("Today appearance gates")
@MainActor
struct TodayAppearanceGateTests {

    private struct Fixture {
        let first: CDLesson
        let third: CDLesson
        let noa: CDStudent
    }

    /// Two children confirmed on a lesson with a successor (the ready queue),
    /// and children presented recently, a month ago, only on a Parsha lesson,
    /// never, and one withdrawn.
    private func seed(in context: NSManagedObjectContext) throws -> Fixture {
        let first = CoreDataTestHelpers.seedLesson(in: context, name: "Commutative", area: "Math", sequence: "Laws")
        first.orderInSequence = 10
        let second = CoreDataTestHelpers.seedLesson(in: context, name: "Distributive", area: "Math", sequence: "Laws")
        second.orderInSequence = 20
        let third = CoreDataTestHelpers.seedLesson(in: context, name: "Associative", area: "Math", sequence: "Laws")
        third.orderInSequence = 30
        let parsha = CoreDataTestHelpers.seedLesson(in: context, name: "Bereshit", area: "Parsha", sequence: "Parsha")
        let avital = CoreDataTestHelpers.seedStudent(in: context, firstName: "Avital", lastName: "B")
        let maya = CoreDataTestHelpers.seedStudent(in: context, firstName: "Maya", lastName: "S")
        let liat = CoreDataTestHelpers.seedStudent(in: context, firstName: "Liat", lastName: "K")
        let noa = CoreDataTestHelpers.seedStudent(in: context, firstName: "Noa", lastName: "C")
        CoreDataTestHelpers.seedStudent(in: context, firstName: "Wendy", lastName: "W", enrollmentStatus: .withdrawn)

        let now = Date()
        let given = PresentationFactory.makePresented(
            lesson: first, students: [avital], presentedAt: now.addingTimeInterval(-86_400), context: context
        )
        given.confirmStudent(try #require(avital.id))
        let monthAgo = now.addingTimeInterval(-30 * 86_400)
        let old = PresentationFactory.makePresented(
            lesson: first, students: [maya], presentedAt: monthAgo, createdAt: monthAgo, context: context
        )
        old.confirmStudent(try #require(maya.id))
        _ = PresentationFactory.makePresented(lesson: parsha, students: [liat], presentedAt: now, context: context)
        #expect(CoreDataTestHelpers.save(context))
        return Fixture(first: first, third: third, noa: noa)
    }

    private func freshQueue(_ context: NSManagedObjectContext) -> [ReadyForNextItem] {
        TodayViewModel.buildReadyForNext(lessons: nil, in: context)
    }

    /// What one appearance does to the model: the old path invalidated the
    /// queue first.
    private func appear(_ viewModel: TodayViewModel, old: Bool = false) {
        if old { viewModel.invalidateReadyForNext() }
        viewModel.reload()
    }

    @Test("Five returns with nothing changed build the queue once, not five times")
    func repeatedAppearancesBuildOnce() async throws {
        let context = try CoreDataTestHelpers.makeContext()
        _ = try seed(in: context)
        let before = TodayViewModel(context: context)
        let after = TodayViewModel(context: context)

        for _ in 0..<5 {
            appear(before, old: true)
            appear(after)
        }

        #expect(before.readyForNextBuildCount == 5)
        #expect(after.readyForNextBuildCount == 1)

        await before.readyForNextSettled()
        await after.readyForNextSettled()
        #expect(after.readyForNext == before.readyForNext)
        #expect(after.readyForNext == freshQueue(context))
    }

    @Test("An input change rebuilds on the next return; unrelated edits do not")
    func inputChangesRebuild() async throws {
        let context = try CoreDataTestHelpers.makeContext()
        let fixture = try seed(in: context)
        let viewModel = TodayViewModel(context: context)
        appear(viewModel)
        #expect(viewModel.readyForNextBuildCount == 1)

        // Attendance isn't read by the queue.
        CoreDataTestHelpers.seedAttendance(in: context, studentID: try #require(fixture.noa.id), date: Date())
        #expect(CoreDataTestHelpers.save(context))
        appear(viewModel)
        #expect(viewModel.readyForNextBuildCount == 1)

        // A lesson reorder moves the queue.
        fixture.third.orderInSequence = 15
        #expect(CoreDataTestHelpers.save(context))
        appear(viewModel)
        #expect(viewModel.readyForNextBuildCount == 2)
        await viewModel.readyForNextSettled()
        #expect(viewModel.readyForNext == freshQueue(context))
    }
}
