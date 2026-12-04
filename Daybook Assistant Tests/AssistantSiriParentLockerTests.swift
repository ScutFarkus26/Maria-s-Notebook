import Foundation
import CoreData
import Synchronization
import Testing
@testable import Daybook_Assistant

// The review of the 2026-11-05 fixes, Siri's side (`AssistantParentLockerAnswersTests`
// has the rest): its Undo waits out a Close Arrival send under way (W1), and its
// Close Arrival says when part of the class went (W7), on the real sync.
// Tests set the engine's `closeArrivalSendUnderWay` by hand, as the engine
// sets it during a run.

/// Siri's Close Arrival on a class of two: Ari in already, Maya marked absent.
@MainActor
struct SiriTestClosedClass {
    let siri: SiriAttendance
    let day: Date
    let maya: CDStudent

    init() async throws {
        day = try AssistantTestSupport.day("2031-01-20")
        let stack = try AssistantTestSupport.makeStack()
        let context = stack.viewContext
        let ari = AssistantTestSupport.student("Ari", "Cedar", in: context)
        maya = AssistantTestSupport.student("Maya", "Stone", in: context)
        let attendance = CDAttendanceStore(context: context, role: .assistant)
        let record = try #require(try attendance.ensureRecord(for: ari, on: day))
        #expect(attendance.updateStatus(record, to: .present))
        #expect(context.safeSave())
        ParentLockerTestSettings.pick(.parentLocker, in: context)
        siri = SiriAttendance(stack: stack, role: .assistant, today: day.addingTimeInterval(9 * 3_600))
        #expect(try await AssistantSiriCommands.closeArrival(siri) == 1)
    }

    /// Siri's memories of the close, cleared after each test.
    func forget() {
        SiriAttendanceChange.forget()
        AttendanceLatePhase.setLate(false, on: day)
    }

    /// `siri`, with its Undo reading `sync` and waiting at most `wait`.
    func undoing(with sync: ParentLockerSync, waitingAtMost wait: Duration) -> SiriAttendance {
        var undoing = siri
        undoing.parentLocker = { sync }
        undoing.parentLockerWait = wait
        return undoing
    }

    /// The class's sync over `transport`, as the Assistant makes it, signed
    /// in, recording each send in `recorded`.
    func sync(
        over transport: any ParentLockerTransport, recorded: ParentLockerSendCount = ParentLockerSendCount()
    ) -> ParentLockerSync {
        var dependencies = ParentLockerSync.Dependencies(store: ParentLockerCoreDataStore(
            context: siri.context, sendRecorded: { _ in recorded.value += 1 }, fixedRole: .assistant
        ))
        dependencies.secrets = ParentLockerTestSecrets()
        dependencies.makeTransport = { _, _, _ in transport }
        dependencies.clock = ParentLockerTestClock(siri.today)
        dependencies.policy = .live
        dependencies.unsent = ParentLockerMemoryUnsentStore()
        dependencies.refusals = ParentLockerMemoryRefusalStore()
        dependencies.importsExpected = false
        let sync = ParentLockerSync(dependencies: dependencies)
        sync.refreshSignIn()
        return sync
    }
}

// In `AssistantSiriTests`, so they run one at a time with it: closing
// arrival writes the app's own Late and Siri memories.
extension AssistantSiriTests {

    private static func message(_ error: any Error) -> String? {
        (error as? SiriAttendanceError).map { String(localized: $0.localizedStringResource) }
    }

    // MARK: - W1: Siri's Undo while Close Arrival's send is under way

    @Test("W1: Siri waits at most 8 s for Close Arrival's send before undoing it")
    func siriUndoWaitIsEightSeconds() {
        #expect(SiriAttendance.parentLockerWait == .seconds(8))
        #expect(AssistantSiriCommands.siriSendWait == SiriAttendance.parentLockerWait)
    }

    @Test("W1: Siri's Undo while the send is still going waits for it, then says ParentLocker keeps the absences",
          .timeLimit(.minutes(1)))
    func siriUndoWaitsOutTheSend() async throws {
        let closed = try await SiriTestClosedClass()
        defer { closed.forget() }
        let site = ParentLockerTestSite()
        let gate = ParentLockerSaveGate()
        let recorded = ParentLockerSendCount()
        let sync = closed.sync(
            over: ParentLockerSlowTransport(inner: ParentLockerTestTransport(site: site), gate: gate),
            recorded: recorded
        )
        #expect(await AssistantSiriCommands.sendAfterClose(closed.siri, marked: 1, sync: sync, waitsAtMost: .milliseconds(100))
            == .onItsWay)
        #expect(await eventually { gate.waiting })
        // As the engine says it from the moment the send was taken to run.
        sync.closeArrivalSendUnderWay = true

        let undoing = closed.undoing(with: sync, waitingAtMost: .seconds(5))
        let undo = Task { try await undoing.undoLast() }
        try await Task.sleep(for: .milliseconds(200))
        #expect(try closed.siri.status(of: closed.maya) == .absent, "nothing is undone while the send is under way")
        #expect(AttendanceLatePhase.isLate(on: closed.day))

        // The save lands, the day is recorded, and the run ends.
        gate.open()
        #expect(await eventually { recorded.value > 0 })
        sync.closeArrivalSendUnderWay = false
        let said = try await undo.value
        #expect(said == "Done. Arrival is open again. " + SiriAttendanceChange.parentLockerKeepsAbsences)
        #expect(site.saves.first?.entries.count == 2, "the whole class went, Maya's absence with it")
        #expect(try closed.siri.status(of: closed.maya) == .unmarked, "undone here once the send had ended")
    }

    @Test("W1: still going after the wait, Siri's Undo leaves everything as it was and says to try again",
          .timeLimit(.minutes(1)))
    func siriUndoRefusedWhileStillUnderWay() async throws {
        let closed = try await SiriTestClosedClass()
        defer { closed.forget() }
        let (sync, _) = ParentLockerTestSite().sync(on: closed.siri.context, at: closed.siri.today)
        sync.closeArrivalSendUnderWay = true
        let undoing = closed.undoing(with: sync, waitingAtMost: .milliseconds(200))

        await #expect {
            try await undoing.undoLast()
        } throws: { error in
            Self.message(error) == "Attendance is going to ParentLocker right now, so it can't be undone yet. "
                + "Try again in a moment."
        }
        #expect(try closed.siri.status(of: closed.maya) == .absent, "nothing undone")
        #expect(AttendanceLatePhase.isLate(on: closed.day), "arrival is still closed")
        #expect(SiriAttendanceChange.last() != nil, "kept, so asking again can undo it")

        // The run ended with nothing gone: asking again undoes it.
        sync.closeArrivalSendUnderWay = false
        #expect(try await undoing.undoLast() == "Done. Arrival is open again.")
        #expect(try closed.siri.status(of: closed.maya) == .unmarked)
    }

    @Test("W1: an Undo after part of the class went says ParentLocker may keep those absences",
          .timeLimit(.minutes(1)))
    func siriUndoAfterPartWent() async throws {
        let closed = try await SiriTestClosedClass()
        defer { closed.forget() }
        let (sync, _) = ParentLockerTestSite().sync(on: closed.siri.context, at: closed.siri.today)
        sync.closeArrivalSendUnderWay = true
        let undoing = closed.undoing(with: sync, waitingAtMost: .seconds(5))
        let undo = Task { try await undoing.undoLast() }
        try await Task.sleep(for: .milliseconds(100))
        // One class saved and the other couldn't be reached: a retry waits.
        sync.status = ParentLockerStatus(state: .retrying)
        sync.closeArrivalSendUnsent = false
        sync.closeArrivalSendUnderWay = false
        #expect(try await undo.value == "Done. Arrival is open again. " + SiriAttendance.parentLockerMayKeepAbsences)
    }

    @Test("W1: an Undo of one child's mark doesn't wait for Close Arrival's send", .timeLimit(.minutes(1)))
    func siriUndoOfAMarkDoesNotWait() async throws {
        let closed = try await SiriTestClosedClass()
        defer { closed.forget() }
        let (sync, _) = ParentLockerTestSite().sync(on: closed.siri.context, at: closed.siri.today)
        sync.closeArrivalSendUnderWay = true
        let undoing = closed.undoing(with: sync, waitingAtMost: .seconds(30))
        _ = try await undoing.markHere(closed.maya)
        let started = ContinuousClock.now
        #expect(try await undoing.undoLast() == "Done. Maya isn't marked late anymore.")
        #expect(ContinuousClock.now - started < .seconds(5))
    }

    // MARK: - W7 on the real sync: part of the class went

    @Test("W7: Siri's Close Arrival after one class went and the other couldn't be read says part of it went",
          .timeLimit(.minutes(1)))
    func siriSaysPartWent() async throws {
        let closed = try await SiriTestClosedClass()
        defer { closed.forget() }
        let site = ParentLockerTwoClassSite()
        let sync = closed.sync(over: ParentLockerTwoClassTransport(site: site))

        let outcome = await AssistantSiriCommands.sendAfterClose(closed.siri, marked: 1, sync: sync)
        #expect(site.saves.map(\.course.courseID) == [ParentLockerTwoClassSite.ariClass.courseID])
        #expect(outcome == .partlySent(.retrying))
        #expect(!AssistantSiriCommands.closedDialog(marked: 1, parentLocker: outcome)
            .contains("hasn't gone to ParentLocker yet"))
    }
}

// MARK: - #7: Siri answers within 8 s, and the send keeps going

// In `AssistantSiriTests`, so they run one at a time with it: closing
// arrival writes the app's own Late and Siri memories.
extension AssistantSiriTests {

    private static let slowSendMonday = "2031-01-13"

    @Test("Siri waits at most 8 s for ParentLocker (#7)")
    func siriWaitsAtMostEightSeconds() {
        #expect(AssistantSiriCommands.siriSendWait == .seconds(8))
    }

    @Test("A slow ParentLocker: Siri answers that it's on its way, and the send finishes and is recorded after (#7)",
          .timeLimit(.minutes(1)))
    func siriAnswersWhileTheSendGoesOn() async throws {
        let day = try AssistantTestSupport.day(Self.slowSendMonday)
        defer {
            SiriAttendanceChange.forget()
            AttendanceLatePhase.setLate(false, on: day)
        }
        let stack = try AssistantTestSupport.makeStack()
        let context = stack.viewContext
        let ari = AssistantTestSupport.student("Ari", "Cedar", in: context)
        AssistantTestSupport.student("Maya", "Stone", in: context)
        let attendance = CDAttendanceStore(context: context, role: .assistant)
        let record = try #require(try attendance.ensureRecord(for: ari, on: day))
        #expect(attendance.updateStatus(record, to: .present))
        #expect(context.safeSave())
        ParentLockerTestSettings.pick(.parentLocker, in: context)
        let siri = SiriAttendance(stack: stack, role: .assistant, today: day.addingTimeInterval(9 * 3_600))
        #expect(try await AssistantSiriCommands.closeArrival(siri) == 1)

        let site = ParentLockerTestSite()
        let gate = ParentLockerSaveGate()
        let recorded = ParentLockerSendCount()
        var dependencies = ParentLockerSync.Dependencies(store: ParentLockerCoreDataStore(
            context: context, sendRecorded: { _ in recorded.value += 1 }, fixedRole: .assistant
        ))
        dependencies.secrets = ParentLockerTestSecrets()
        dependencies.makeTransport = { _, _, _ in
            ParentLockerSlowTransport(inner: ParentLockerTestTransport(site: site), gate: gate)
        }
        dependencies.clock = ParentLockerTestClock(siri.today)
        dependencies.policy = .live
        dependencies.unsent = ParentLockerMemoryUnsentStore()
        dependencies.refusals = ParentLockerMemoryRefusalStore()
        dependencies.importsExpected = false
        let sync = ParentLockerSync(dependencies: dependencies)
        sync.refreshSignIn()

        // ParentLocker holds the save; Siri answers once its wait is up.
        let outcome = await AssistantSiriCommands.sendAfterClose(siri, marked: 1, sync: sync, waitsAtMost: .milliseconds(200))
        #expect(outcome == .onItsWay)
        #expect(AssistantSiriCommands.closedDialog(marked: 1, parentLocker: outcome)
            == "Arrival is closed. 1 child is marked absent. Attendance is on its way to ParentLocker.")
        #expect(site.saves.isEmpty, "nothing had reached ParentLocker when Siri answered")
        #expect(await eventually { gate.waiting }, "the save is still under way, not cancelled")
        #expect(site.saves.isEmpty)

        // The save goes through: the class reaches ParentLocker and the day is recorded.
        gate.open()
        #expect(await eventually { !site.saves.isEmpty && recorded.value > 0 })
        #expect(site.saves.first?.entries.count == 2, "the whole class went")
        #expect(AttendanceEmailLog.latestSend(on: day, in: context)?.channel == .parentLocker)
        #expect(sync.status.state == .upToDate)
    }

    @Test("A quick ParentLocker: Siri still says how it went (#7)")
    func siriSaysHowAQuickSendWent() async throws {
        let day = try AssistantTestSupport.day(Self.slowSendMonday)
        defer {
            SiriAttendanceChange.forget()
            AttendanceLatePhase.setLate(false, on: day)
        }
        let stack = try AssistantTestSupport.makeStack()
        let context = stack.viewContext
        AssistantTestSupport.student("Ari", "Cedar", in: context)
        #expect(context.safeSave())
        ParentLockerTestSettings.pick(.parentLocker, in: context)
        let siri = SiriAttendance(stack: stack, role: .assistant, today: day.addingTimeInterval(9 * 3_600))
        #expect(try await AssistantSiriCommands.closeArrival(siri) == 1)
        let sync = FakeParentLockerSender(endsOn: .pageChanged)
        #expect(await AssistantSiriCommands.sendAfterClose(siri, marked: 1, sync: sync) == .pageChanged)
        #expect(sync.sentDays == [siri.today])
    }
}

// In `AssistantSiriTests`, so they run one at a time with it: closing
// arrival writes the app's own Late and Siri memories.
extension AssistantSiriTests {

    private static let closeWithAriMonday = "2031-01-06"

    /// Ari in already, and Maya not: Siri closes arrival, marking Maya absent.
    private static func siriClosesWithAriIn() async throws -> (SiriAttendance, Date) {
        let day = try AssistantTestSupport.day(Self.closeWithAriMonday)
        let stack = try AssistantTestSupport.makeStack()
        let context = stack.viewContext
        let ari = AssistantTestSupport.student("Ari", "Cedar", in: context)
        AssistantTestSupport.student("Maya", "Stone", in: context)
        let store = CDAttendanceStore(context: context, role: .assistant)
        let record = try #require(try store.ensureRecord(for: ari, on: day))
        #expect(store.updateStatus(record, to: .present))
        #expect(context.safeSave())
        ParentLockerTestSettings.pick(.parentLocker, in: context)
        let siri = SiriAttendance(stack: stack, role: .assistant, today: day.addingTimeInterval(9 * 3_600))
        #expect(try await AssistantSiriCommands.closeArrival(siri) == 1)
        return (siri, day)
    }

    @Test("H2: Siri's Undo stops the retry of a Close Arrival whose send failed, and arrival is open again")
    func siriUndoStopsTheRetry() async throws {
        let (siri, day) = try await Self.siriClosesWithAriIn()
        defer {
            SiriAttendanceChange.forget()
            AttendanceLatePhase.setLate(false, on: day)
        }
        let site = ParentLockerTestSite()
        site.failuresLeft = 1
        let (sync, clock) = site.sync(on: siri.context, at: siri.today)
        // Siri says it tries again by itself (2026-11-05 bug hunt, #17).
        #expect(await AssistantSiriCommands.sendAfterClose(siri, marked: 1, sync: sync) == .retrying)
        #expect(site.saves.isEmpty)

        // "Undo that", as `SiriHost.closeArrivalUndone` does it with the class's sync.
        #expect(try await siri.undoLast() == "Done. Arrival is open again.")
        AssistantSiriCommands.undoCloseSend(on: siri.today, sync: sync)
        clock.advance(by: ParentLockerSync.retryWaits[0])
        await sync.runDue()
        #expect(site.saves.isEmpty, "the reopened class doesn't go: Ari's Present waits for arrival to close")
        #expect(!sync.isAfter(sync.store.day(siri.today, withChildren: false), on: siri.today))
    }

    @Test("Siri's Close Arrival says plainly when ParentLocker isn't expecting attendance today")
    func siriCloseArrivalNotExpected() async throws {
        let (siri, day) = try await Self.siriClosesWithAriIn()
        defer {
            SiriAttendanceChange.forget()
            AttendanceLatePhase.setLate(false, on: day)
        }
        let site = ParentLockerTestSite()
        site.notExpectedToday = true
        let (sync, _) = site.sync(on: siri.context, at: siri.today)
        let outcome = await AssistantSiriCommands.sendAfterClose(siri, marked: 1, sync: sync)
        #expect(AssistantSiriCommands.closedDialog(marked: 1, parentLocker: outcome)
            == "Arrival is closed. 1 child is marked absent. ParentLocker isn't expecting attendance today.")
        #expect(site.saves.isEmpty)
    }
}
