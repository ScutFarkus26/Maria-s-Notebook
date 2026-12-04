import Foundation
import CoreData
import Testing
@testable import Daybook_Assistant

// "We need…" naming a staple with a quantity, and what the tab does when a
// save fails: the sheet stays open and the office run says so (bug hunt
// 2026-10-09 #21, #26). And a share that's View only, where nothing is
// changed or saved at all (bug hunt 2026-11-02 #29).
@Suite("Assistant Restock: We need… and saves that fail")
@MainActor
struct AssistantRestockSaveTests: AssistantRestockFixture {

    private let stack: CoreDataStack

    init() throws {
        stack = try AssistantTestSupport.makeStack()
    }

    var context: NSManagedObjectContext { stack.viewContext }

    @Test("Naming a staple puts her chosen quantity on its need, until the guide has asked for it")
    func weNeedStapleQuantity() throws {
        let towels = try staple("Paper Towels", place: "Sink")
        let tab = model()

        #expect(tab.addNeed("Paper towels", source: .office, quantity: 4) == .markedStaple)
        let need = try #require(RestockService.openNeeds(for: towels, in: context).first)
        #expect(need.quantity == 4)
        #expect(!context.hasChanges)

        // The default of one leaves the count she set.
        #expect(tab.addNeed("Paper towels", source: .office, quantity: 1) == .markedStaple)
        #expect(need.quantity == 4)

        // Once the guide has asked for it (an order), what was asked stands.
        need.source = .order
        RestockService.markRequested([need], from: "Office")
        #expect(context.safeSave())
        #expect(need.requestedAt != nil)
        #expect(tab.addNeed("Paper towels", source: .office, quantity: 9) == .markedStaple)
        #expect(need.quantity == 4)
        #expect(RestockService.openNeeds(for: towels, in: context).count == 1)
    }

    @Test("A We need… that doesn't save says so and keeps the sheet's add; the same add again saves it once")
    func weNeedSaveFails() throws {
        let saver = FailingSave()
        let tab = model(save: saver.save)

        #expect(tab.addNeed("Glue sticks", source: .office, quantity: 2) == .notSaved)
        #expect(tab.errorMessage == AssistantRestockModel.saveFailedMessage)
        #expect(context.hasChanges)

        // Tapped again, still failing: still not saved, not "already on the list".
        #expect(tab.addNeed("Glue sticks", source: .office, quantity: 2) == .notSaved)

        saver.fails = false
        #expect(tab.addNeed("Glue sticks", source: .office, quantity: 2) == .added)
        #expect(tab.errorMessage == nil)
        #expect(!context.hasChanges)
        #expect(tab.officeRun.count { $0.title == "Glue sticks" } == 1)
        // Now saved, the same add is a duplicate.
        #expect(tab.addNeed("Glue sticks", source: .office, quantity: 2) == .alreadyListed)
    }

    @Test("Marking a staple Out that doesn't save says so")
    func weNeedStapleSaveFails() throws {
        let towels = try staple("Paper Towels", place: "Sink")
        let saver = FailingSave()
        let tab = model(save: saver.save)

        #expect(tab.addNeed("Paper towels", source: .office, quantity: 3) == .notSaved)
        #expect(tab.errorMessage != nil)
        #expect(towels.level == .out)

        saver.fails = false
        #expect(tab.addNeed("Paper towels", source: .office, quantity: 3) == .markedStaple)
        #expect(!context.hasChanges)
        #expect(RestockService.openNeeds(for: towels, in: context).first?.quantity == 3)
    }

    @Test("A check-off that doesn't save leaves the error for the office run to show")
    func officeRunSaveFails() throws {
        try staple("Toilet Paper", level: .out)
        let saver = FailingSave()
        let tab = model(save: saver.save)
        tab.toggleCheckOff(try #require(tab.officeRun.first))
        #expect(!tab.flush())
        #expect(tab.errorMessage == AssistantRestockModel.saveFailedMessage)
        saver.fails = false
        #expect(tab.flush())
        #expect(tab.errorMessage == nil)
    }

    // MARK: - View only (bug hunt 2026-11-02 #29)

    @Test("Added as View only, the tab changes nothing and says so; let make changes, it changes again")
    func viewOnlyChangesNothing() throws {
        // Out, with its need left unopened: the load's reconcile would open it.
        let paper = try staple("Toilet Paper")
        let towels = try staple("Paper Towels", level: .low)
        paper.levelRaw = RestockLevel.out.rawValue
        #expect(context.safeSave())
        let share = ShareSwitch()
        let tab = AssistantRestockModel(
            context: context, container: nil, author: { AssistantRestockTestSupport.ana }, saveDelay: .seconds(600),
            readOnly: { share.viewOnly }
        )
        tab.load()
        #expect(tab.isViewOnly)
        #expect(!context.hasChanges, "no reconcile: its saves would never reach the guide")
        let need = try #require(tab.officeRun.first)
        let openNeeds = RestockService.openNeeds(in: context).count

        #expect(!tab.tap(towels))
        tab.setLevel(towels, to: .stocked)
        tab.setNote("Top shelf", for: towels)
        tab.toggleCheckOff(need)
        #expect(tab.addNeed("Glue sticks", source: .office, quantity: 1) == .nothing)
        #expect(towels.level == .low && towels.notes.isEmpty)
        #expect(!tab.isCheckedOff(need))
        #expect(RestockService.openNeeds(in: context).count == openNeeds)
        #expect(!context.hasChanges)
        #expect(AssistantSyncStatusView.viewOnlyMessage
            == "Your guide added you to view only. Ask them to let you make changes.")

        share.viewOnly = false
        #expect(tab.tap(towels), "a change notes the share's new state at once")
        #expect(!tab.isViewOnly)
        #expect(towels.level == .out)
    }
}

/// The share's View only state, flipped mid-test (main-actor, so the model's
/// `readOnly` closure can read it).
@MainActor private final class ShareSwitch {
    var viewOnly = true
}

// What "Try again" does after a Restock save fails (bug hunt 2026-10-10, #25),
// and a "Couldn't save" left on the tab by a save that later worked (2026-10-20).
@Suite("Assistant Restock: Try again after a failed save")
@MainActor
struct AssistantRestockRetryTests: AssistantRestockFixture {

    private let stack: CoreDataStack

    init() throws {
        stack = try AssistantTestSupport.makeStack()
    }

    var context: NSManagedObjectContext { stack.viewContext }

    private func model(_ saver: FailingSave) -> AssistantRestockModel {
        AssistantRestockTestSupport.model(in: context, save: saver.save)
    }

    private func openNeeds(titled title: String) -> [CDOrderItem] {
        RestockService.openNeeds(in: context, store: nil).filter { $0.title == title }
    }

    // MARK: - #25 We need… tapped again after a failed save

    @Test("Tapped again with a new count, We need… saves the new count on one need")
    func retrySavesNewQuantity() {
        let saver = FailingSave()
        let tab = model(saver)
        #expect(tab.addNeed("Glue sticks", source: .office, quantity: 2) == .notSaved)

        saver.fails = false
        #expect(tab.addNeed("Glue sticks", source: .office, quantity: 5) == .added)
        #expect(!context.hasChanges)
        let needs = openNeeds(titled: "Glue sticks")
        #expect(needs.count == 1)
        #expect(needs.first?.quantity == 5)
    }

    @Test("Tapped again with the other source, or a corrected name, We need… leaves one need, as the sheet says")
    func retryReplacesTheUnsavedAdd() {
        let saver = FailingSave()
        let tab = model(saver)
        #expect(tab.addNeed("Glue stick", source: .office, quantity: 1) == .notSaved)
        // Still failing, she corrects the name: still only one waiting.
        #expect(tab.addNeed("Glue sticks", source: .office, quantity: 1) == .notSaved)
        #expect(context.insertedObjects.count { $0 is CDOrderItem } == 1)

        saver.fails = false
        #expect(tab.addNeed("Glue sticks", source: .order, quantity: 1) == .added)
        #expect(openNeeds(titled: "Glue stick").isEmpty)
        let needs = openNeeds(titled: "Glue sticks")
        #expect(needs.count == 1)
        #expect(needs.first?.source == .order)
    }

    @Test("An add that didn't save stays when the sheet closes, and a later sheet's add doesn't replace it")
    func closedSheetKeepsItsAdd() {
        let saver = FailingSave()
        let tab = model(saver)
        #expect(tab.addNeed("Tape", source: .office, quantity: 1) == .notSaved)
        tab.weNeedClosed()

        saver.fails = false
        #expect(tab.addNeed("Scissors", source: .office, quantity: 1) == .added)
        #expect(openNeeds(titled: "Tape").count == 1)
        #expect(openNeeds(titled: "Scissors").count == 1)
    }

    // MARK: - #25 The office run's Try Again

    @Test("Try Again saves a check-off that didn't save, and leaves it checked off")
    func tryAgainKeepsTheCheckOff() throws {
        try AssistantRestockTestSupport.staple("Toilet Paper", level: .out, in: context)
        let saver = FailingSave()
        let tab = model(saver)
        let need = try #require(tab.officeRun.first)
        tab.toggleCheckOff(need)
        #expect(!tab.flush())
        #expect(tab.errorMessage == AssistantRestockModel.saveFailedMessage)
        #expect(tab.errorMessage?.contains("Try again.") == false)

        saver.fails = false
        #expect(tab.flush())
        #expect(tab.errorMessage == nil)
        #expect(need.receivedAt != nil)
        #expect(tab.isCheckedOff(need))
    }

    @Test("Once another save has written the change, Try Again clears the message")
    func tryAgainAfterAnotherSave() throws {
        // A one-off from the office: its check-off writes no history line, so
        // nothing new waits to go into the share once the context is saved.
        _ = try #require(RestockService.addOneOff(
            title: "Tape", source: .office, by: AssistantRestockTestSupport.guide, in: context
        ))
        #expect(context.safeSave())
        let saver = FailingSave()
        let tab = model(saver)
        tab.toggleCheckOff(try #require(tab.officeRun.first))
        #expect(!tab.flush())
        #expect(tab.errorMessage != nil)

        // The attendance grid saves the same context.
        #expect(context.safeSave())
        #expect(tab.flush())
        #expect(tab.errorMessage == nil)
    }

    @Test("Back on the tab, a save that worked on another tab clears Couldn't save")
    func appearingClearsStaleBanner() throws {
        let towels = try AssistantRestockTestSupport.staple("Paper Towels", in: context)
        let failing = FailingSave()
        let tab = AssistantRestockTestSupport.model(in: context, save: failing.save)
        tab.tap(towels)
        #expect(!tab.flush())
        #expect(tab.errorMessage != nil)

        // Off the tab, the attendance grid saves the same context, and it works now.
        failing.fails = false
        #expect(context.safeSave())
        #expect(tab.errorMessage != nil)

        tab.appeared()
        #expect(tab.errorMessage == nil)
    }
}
