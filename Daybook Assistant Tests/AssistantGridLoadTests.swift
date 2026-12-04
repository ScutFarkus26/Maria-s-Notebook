import Foundation
import CoreData
import Testing
@testable import Daybook_Assistant

// The grid's loads: an import's reload after she left the tab (#24), a screen
// started in the background (#22), the reminder, Control Center and Siri
// loads (#6), the lock read once (#23), and an Undo a lock refused (#24).
@Suite("Assistant grid loads")
@MainActor
struct AssistantGridLoadTests {

    // MARK: - #24 Leaving the tab drops an import's reload still settling

    @Test("An import's reload still settling when she leaves the tab doesn't run")
    func settlingReloadEndsWithTheTab() async throws {
        let fixture = try AssistantGridFixture()
        fixture.classOf(["Ari"])
        let model = fixture.model()
        let following = Task { await model.followRemoteImports(into: "store") }
        await Task.yield()
        let loads = model.loadGeneration
        model.importReloader?.importFinished()
        following.cancel()
        await following.value
        try await Task.sleep(for: .milliseconds(1_500))
        #expect(model.loadGeneration == loads)
    }

    @Test("On the tab, an import still reloads the day once it settles")
    func settlingReloadRunsOnTheTab() async throws {
        let fixture = try AssistantGridFixture()
        fixture.classOf(["Ari"])
        let model = fixture.model()
        let following = Task { await model.followRemoteImports(into: "store", isInBackground: false) }
        await Task.yield()
        let loads = model.loadGeneration
        model.importReloader?.importFinished()
        try await Task.sleep(for: .milliseconds(1_500))
        #expect(model.loadGeneration == loads + 1)
        following.cancel()
        await following.value
    }

    // MARK: - #22 A screen first shown in the background starts away

    @Test("A screen first shown with the app in the background holds imports for the return")
    func startsAwayInTheBackground() async throws {
        let fixture = try AssistantGridFixture()
        fixture.classOf(["Ari"])
        let model = fixture.model()
        let away = Task { await model.followRemoteImports(into: "store", isInBackground: true) }
        await Task.yield()
        #expect(model.importReloader?.isAway == true)
        away.cancel()
        await away.value

        let inFront = Task { await model.followRemoteImports(into: "store", isInBackground: false) }
        await Task.yield()
        #expect(model.importReloader?.isAway == false)
        inFront.cancel()
        await inFront.value
    }

    // MARK: - #6 One load per trip back, and none for nothing new

    @Test("A tapped reminder doesn't load today again when it's already on screen")
    func showTodayOnToday() throws {
        let fixture = try AssistantGridFixture()
        fixture.classOf(["Ari"])
        let model = fixture.model()
        let loads = model.loadGeneration
        model.showToday()
        #expect(model.loadGeneration == loads)

        // Away, it loads: the tap may come before the return.
        model.followScene(isActive: false)
        model.showToday()
        #expect(model.loadGeneration == loads + 1)
    }

    @Test("A tapped reminder still brings today back from another day")
    func showTodayFromAnotherDay() throws {
        let fixture = try AssistantGridFixture()
        fixture.classOf(["Ari"])
        let clock = AssistantGridFixture.Clock(fixture.monday.addingTimeInterval(9 * 3_600))
        let friday = try AssistantTestSupport.day("2031-01-03")
        let model = fixture.model(on: friday, clock: clock)
        model.showToday()
        #expect(model.date == fixture.monday)
    }

    @Test("Back from Control Center with nothing new, the day doesn't load again")
    func inactiveFlipWithNothingNew() throws {
        let fixture = try AssistantGridFixture()
        fixture.classOf(["Ari"])
        let model = fixture.model()
        let loads = model.loadGeneration
        model.followScene(isActive: false)
        model.returnedToApp(fromBackground: false)
        #expect(model.loadGeneration == loads)

        // Back from the background, it loads as always.
        model.followScene(isActive: false)
        model.returnedToApp(fromBackground: true)
        #expect(model.loadGeneration == loads + 1)
    }

    @Test("Back from a moment away after midnight, the grid goes to today")
    func inactiveFlipAfterTheDayTurned() throws {
        let fixture = try AssistantGridFixture()
        fixture.classOf(["Ari"])
        let clock = AssistantGridFixture.Clock(fixture.monday.addingTimeInterval(9 * 3_600))
        let model = fixture.model(clock: clock)
        model.followScene(isActive: false)
        clock.now = fixture.monday.addingTimeInterval(33 * 3_600)
        model.returnedToApp(fromBackground: false)
        #expect(model.date == (try AssistantTestSupport.day("2031-01-07")))
    }

    @Test("A Siri mark waits for the app's return while it's away, and none loads off the tab")
    func siriMarkFollowsTheScreen() async throws {
        let fixture = try AssistantGridFixture()
        fixture.classOf(["Ari"])
        let model = fixture.model()
        let following = Task { await model.followRemoteImports(into: "store", isInBackground: false) }
        await Task.yield()
        let loads = model.loadGeneration

        // On screen: at once.
        model.siriChanged()
        #expect(model.loadGeneration == loads + 1)

        // Siri over the app: held, then shown by the return, once.
        model.followScene(isActive: false)
        model.siriChanged()
        #expect(model.loadGeneration == loads + 1)
        model.returnedToApp(fromBackground: false)
        #expect(model.loadGeneration == loads + 2)

        // Another tab: nothing; the tab's return loads.
        following.cancel()
        await following.value
        model.siriChanged()
        #expect(model.loadGeneration == loads + 2)
    }

    // MARK: - #24 An Undo refused by a lock says so

    @Test("An Undo on a day locked meanwhile reports it didn't go back, so the send stays")
    func lockedUndoDoesNotGoBack() throws {
        let fixture = try AssistantGridFixture()
        fixture.classOf(["Ari", "Maya"])
        let model = fixture.model()
        #expect(model.beginLate() == 2)
        let lock = CDAttendanceDayLock(context: fixture.context)
        lock.date = fixture.monday
        #expect(fixture.context.safeSave())
        #expect(!model.returnToArrival(undo: true))
        #expect(model.phase == .late)
    }

    @Test("An Undo on an open day goes back")
    func undoGoesBack() throws {
        let fixture = try AssistantGridFixture()
        fixture.classOf(["Ari", "Maya"])
        let model = fixture.model()
        #expect(model.beginLate() == 2)
        #expect(model.returnToArrival(undo: true))
        #expect(model.phase == .arrival)
        #expect(model.unmarkedCount == 2)
    }

    // MARK: - #23 One lock read per load

    @Test("The role half of the write check, and the grid's marking on a locked day")
    func roleAndLock() throws {
        let fixture = try AssistantGridFixture()
        fixture.classOf(["Ari"])
        #expect(CDAttendanceStore(context: fixture.context, role: .assistant).roleMayWrite)
        #expect(fixture.model().canMark)
        let lock = CDAttendanceDayLock(context: fixture.context)
        lock.date = fixture.monday
        #expect(fixture.context.safeSave())
        let locked = fixture.model()
        #expect(locked.isLocked && !locked.canMark)
    }
}
