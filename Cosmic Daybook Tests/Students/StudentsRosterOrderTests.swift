import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The roster's manual order is repaired by the view model, not the view:
/// a class with no order is numbered, a child sharing a place moves to the
/// end, the fix is saved once, and a second pass finds nothing to do.
@Suite("Students roster manual order")
@MainActor
struct StudentsRosterOrderTests {

    @Test("A class with no order is numbered A–Z, saved, and left alone the second time")
    func numbersAnUnorderedClass() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let cyrus = CoreDataTestHelpers.seedStudent(in: context, firstName: "Cy", lastName: "Lee")
        let ada = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada", lastName: "Stone")
        let ben = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ben", lastName: "Hart")
        #expect(CoreDataTestHelpers.save(context))
        let viewModel = StudentsViewModel()
        let saver = RosterSaver(context: context, coordinator: SaveCoordinator())

        #expect(viewModel.repairManualOrderIfNeeded([cyrus, ada, ben], saver: saver))
        #expect([ada.manualOrder, ben.manualOrder, cyrus.manualOrder] == [0, 1, 2])
        #expect(!context.hasChanges)

        #expect(!viewModel.repairManualOrderIfNeeded([cyrus, ada, ben], saver: saver))
        #expect(!context.hasChanges)
    }

    @Test("A child sharing a place moves to the end; the first keeps it")
    func separatesSharedPlaces() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let ada = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ada")
        ada.manualOrder = 0
        let ben = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ben")
        ben.manualOrder = 1
        let newcomer = CoreDataTestHelpers.seedStudent(in: context, firstName: "Dee")
        newcomer.manualOrder = 1
        #expect(CoreDataTestHelpers.save(context))
        let viewModel = StudentsViewModel()
        let saver = RosterSaver(context: context, coordinator: SaveCoordinator())

        #expect(viewModel.repairManualOrderIfNeeded([ada, ben, newcomer], saver: saver))
        #expect(Set([ada.manualOrder, ben.manualOrder, newcomer.manualOrder]) == [0, 1, 2])
        #expect(ada.manualOrder == 0)
        #expect(!context.hasChanges)
        #expect(!viewModel.repairManualOrderIfNeeded([ada, ben, newcomer], saver: saver))
    }

    @Test("A move within a level section renumbers the class around it and saves")
    func moveRenumbers() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let students = ["Ada", "Ben", "Cy", "Dee"].enumerated().map { index, name in
            let student = CoreDataTestHelpers.seedStudent(in: context, firstName: name)
            student.manualOrder = Int64(index)
            return student
        }
        #expect(CoreDataTestHelpers.save(context))
        let viewModel = StudentsViewModel()

        // The section holds Ben and Dee; Dee moves above Ben.
        viewModel.moveInManualOrder(
            from: IndexSet(integer: 1), to: 0, in: [students[1], students[3]], allStudents: students,
            saver: RosterSaver(context: context, coordinator: SaveCoordinator())
        )
        let order = students.sorted { $0.manualOrder < $1.manualOrder }.map(\.firstName)
        #expect(order == ["Ada", "Dee", "Cy", "Ben"])
        #expect(!context.hasChanges)
    }
}
