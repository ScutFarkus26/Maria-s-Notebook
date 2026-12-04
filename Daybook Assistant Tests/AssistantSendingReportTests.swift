import Foundation
import CoreData
import CloudKit
import Testing
@testable import Daybook_Assistant

// 2026-10-23: the text file she shares from the Classroom screen when marks
// won't send. The log itself comes from the process's own log store, which
// a test can't fill, so the pure parts are checked: the standing lines, which
// of Core Data's lines are kept, and the file's shape.
@Suite("Assistant sending report")
struct AssistantSendingReportTests {

    @Test("The report says what the phone reports, what waits, and the class, in plain words, then the log")
    func text() {
        let standing = AssistantSendingReport.Standing(
            version: "1.1 (26)",
            system: "iOS 26.4.1",
            now: Date(timeIntervalSince1970: 1_000_000),
            network: .init(usable: true, interface: .wifi, lowDataMode: true),
            lowPowerMode: false,
            waiting: 3,
            offline: true,
            stuck: false,
            lastEditSave: 0,
            lastExportStart: 900_000,
            lastImportEnd: 950_000,
            classCode: "DB5879EF"
        ).lines
        let report = AssistantSendingReport.text(standing: standing, log: ["10:00:00  shareAttach  error: stalled"])
        #expect(report.hasPrefix("Daybook Assistant log\nVersion 1.1 (26), iOS 26.4.1\n"))
        #expect(report.contains("Network: Wi-Fi, usable, Low Data Mode on\n"))
        #expect(report.contains("Low Power Mode: off\n"))
        #expect(report.contains("Marks waiting to send: 3 (iCloud couldn't be reached on the last try)\n"))
        #expect(report.contains("Last edit saved: never; last upload began: "))
        #expect(report.contains("Class code: DB5879EF\n"))
        #expect(report.contains("(1 lines):\n\n10:00:00  shareAttach  error: stalled\n"))

        let unknown = AssistantSendingReport.Standing(
            version: "1.1 (26)", system: "iOS 26.4.1", now: Date(), network: nil, lowPowerMode: true,
            waiting: 0, offline: false, stuck: true, lastEditSave: 0, lastExportStart: 0, lastImportEnd: 0,
            classCode: nil
        ).lines
        let empty = AssistantSendingReport.text(standing: unknown, log: [])
        #expect(empty.contains("Network: not known yet\n"))
        #expect(empty.contains("Low Power Mode: on\n"))
        #expect(empty.contains("Marks waiting to send: 0 (a send has run past its time limit)\n"))
        #expect(empty.contains("Class code: none\n"))
        #expect(empty.hasSuffix("(0 lines):\n\n(nothing yet)\n"))
    }

    @Test("Core Data's lines about uploads, imports, setup and errors are kept; its other chatter isn't")
    func coreDataLines() {
        #expect(AssistantSendingReport.keepsCoreDataLine("Finished automatic export - ExportActivity"))
        #expect(AssistantSendingReport.keepsCoreDataLine("Scheduling automated import with activity (Push)"))
        #expect(AssistantSendingReport.keepsCoreDataLine("CloudKit setup failed because there is another instance"))
        #expect(AssistantSendingReport.keepsCoreDataLine("Request was aborted ... Error Domain=NSCocoaErrorDomain"))
        #expect(!AssistantSendingReport.keepsCoreDataLine("CoreData: annotation: Connecting to sqlite database file"))
    }
}

// The review of the 2026-10-20 sync and joining fixes (review b), sending:
// Leave and Wait gave the wrong advice while sending was stuck (item 3); a
// let-go call kept sending to the closed stack (4); CloudKit's wait was cut
// short and the backlog waited for a tap (6); Wait didn't wait for a save
// from before a relaunch (7); a second Download from iCloud again showed the
// join screen (9); and the wiring behind those rules (10).
@Suite("Assistant sending: stuck calls, Wait and Leave", .serialized)
@MainActor
struct AssistantSendingStuckTests {

    // MARK: - 3. Advice while sending is stuck

    @Test("Leave and Wait say to quit and reopen while sending is stuck")
    func stuckAdvice() {
        let stuck = AssistantLeaveError.sendingStuck.errorDescription ?? ""
        #expect(stuck.contains("Quit the app and open it again, then leave"))
        #expect(!stuck.contains("in a minute"))
        let note = AssistantBootstrapper.afterWaitNote
        #expect(note(true, true, nil) == "Your marks aren't sending. Quit the app and open it again, then leave.")
        #expect(note(true, false, nil).contains("Check that this iPhone is online"))
        #expect(note(false, true, nil) == "Your marks have reached your guide. You can leave now.")
    }

    @Test("Wait doesn't spin while a share call is stuck past the watchdog")
    func waitReturnsWhileStuck() async throws {
        let stack = try AssistantTestSupport.makeStack()
        let ids = try Self.marks(1, in: stack)
        let share = StuckShare(), watchdog = ManualWatchdog()
        let attacher = AssistantShareAttacher(
            defaults: AssistantTestSupport.makeDefaults(),
            sleep: { _ in throw CancellationError() },
            attempt: share.attempt,
            watchdog: watchdog.sleep
        )
        attacher.attach(ids, container: stack.container, context: stack.viewContext)
        #expect(await waitUntil { share.inFlight == 1 })
        watchdog.fire()
        #expect(await waitUntil { attacher.sendingLooksStuck })

        let started = ContinuousClock.now
        let left = await AssistantBootstrapper.sendUnsentMarks(
            attacher: attacher, keepAlive: nil, syncRecord: nil, sendingStopped: false, upTo: .seconds(8)
        )
        #expect(ContinuousClock.now - started < .seconds(3), "it said so at once")
        #expect(left == .counted(1))
        share.answerAll()
        #expect(await waitUntil { !attacher.isRunning })
    }

    // MARK: - 4. A let-go call and the closed stack

    @Test("An attempt stops before its next chunk once its stack is closed or rebuilt")
    func attemptStopsOnAClosedStack() throws {
        let old = try AssistantTestSupport.makeStack(), rebuilt = try AssistantTestSupport.makeStack()
        let attemptOn = ObjectIdentifier(old.container)
        let stop = AssistantShareAttacher.stopReason
        #expect(stop(attemptOn, attemptOn, nil) == nil)
        #expect(stop(attemptOn, attemptOn, "held") == "held")
        #expect(stop(attemptOn, ObjectIdentifier(rebuilt.container), nil) == AssistantShareAttacher.stackClosedReason)
        #expect(stop(attemptOn, nil, nil) == AssistantShareAttacher.stackClosedReason)
    }

    // MARK: - 6. CloudKit's wait and the backlog

    @Test("A fresh mark refused offline during CloudKit's wait doesn't cut the wait's retry short")
    func offlineDuringCloudKitsWait() async throws {
        let stack = try AssistantTestSupport.makeStack()
        let share = FakeShare()
        let clock = Date()
        let attacher = AssistantShareAttacher(
            defaults: AssistantTestSupport.makeDefaults(), now: { clock }, sleep: share.sleep, attempt: share.attempt
        )
        share.throttledFor = 300
        attacher.attach(try Self.marks(1, in: stack), container: stack.container, context: stack.viewContext)
        await attacher.waitUntilIdle()
        #expect(share.rests == [300])

        share.throttledFor = nil
        share.offline = true
        let fresh = try Self.marks(1, in: stack)
        attacher.attach(fresh, container: stack.container, context: stack.viewContext)
        await attacher.waitUntilIdle()
        #expect(share.attempts.last == fresh, "only the fresh mark went; the backlog waits")
        #expect(share.rests.last == 300, "the retry is set for the end of CloudKit's wait, not 30 s")
        #expect(attacher.backlogWaitsUntil == clock.addingTimeInterval(300))
    }

    // MARK: - 7. Wait after a relaunch

    @Test("Wait waits for the upload of a save from before a relaunch")
    func waitWaitsForAnEarlierSave() async throws {
        let stack = try AssistantTestSupport.makeStack()
        let record = AssistantSyncRecord(viewContext: stack.viewContext, defaults: AssistantTestSupport.makeDefaults())
        let saved = Date()
        record.saved(at: saved)
        let attacher = AssistantShareAttacher(
            defaults: AssistantTestSupport.makeDefaults(), sleep: { _ in throw CancellationError() }
        )
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            record.record(.init(isExport: true, start: saved.addingTimeInterval(1), end: saved.addingTimeInterval(2),
                                succeeded: true))
        }
        let left = await AssistantBootstrapper.sendUnsentMarks(
            attacher: attacher, keepAlive: nil, syncRecord: record, sendingStopped: false, upTo: .seconds(8)
        )
        #expect(left == nil, "the upload began within the wait")
    }

    // MARK: - 9. A second Download from iCloud again

    @Test("A download still waiting for its membership counts as having been in a class")
    func secondDownloadStillWaits() {
        let defaults = AssistantTestSupport.makeDefaults()
        AssistantClassroomLocalState.noteShareSeen(inZone: "com.apple.coredata.cloudkit.share.ABC", defaults: defaults)

        // The first download: read, forget, remember the wait.
        #expect(AssistantClassroomLocalState.wasInAClass(defaults: defaults))
        AssistantClassroomLocalState.forget(defaults: defaults)
        AssistantClassroomLocalState.noteAwaitsMembership(defaults: defaults)
        // Its start failed again, or the app was reopened: the second still knows.
        #expect(AssistantClassroomLocalState.wasInAClass(defaults: defaults))
        #expect(AssistantClassroomLocalState.awaitsMembership(defaults: defaults))

        AssistantClassroomLocalState.membershipAwaited(defaults: defaults)
        #expect(!AssistantClassroomLocalState.wasInAClass(defaults: defaults))

        // Leave forgets it too.
        AssistantClassroomLocalState.noteAwaitsMembership(defaults: defaults)
        AssistantClassroomLocalState.forget(defaults: defaults)
        #expect(!AssistantClassroomLocalState.awaitsMembership(defaults: defaults))
    }

    // MARK: - 10. The wiring behind the rules

    @Test("Another guide's invitation is refused only while the pinned class is on this phone")
    func anotherGuideNeedsTheClassHere() async throws {
        let stack = try AssistantTestSupport.makeStack()
        let context = stack.viewContext
        let store = try #require(stack.container.persistentStoreCoordinator.persistentStores.first)
        ClassroomRepository(context: context).createMembership(
            classroomZoneID: "com.apple.coredata.cloudkit.share.ABC", role: .assistant, ownerIdentity: "_rivera"
        )
        try context.save()
        let service = ClassroomSharingService(container: stack.container, context: context)

        #expect(!(await service.isInAnotherGuidesClass(invitedBy: "_cohen", sharedStore: store)),
                "no class here yet: nothing to mix with")
        AssistantTestSupport.student("Maya", "Stone", in: context)
        try context.save()
        #expect(await service.isInAnotherGuidesClass(invitedBy: "_cohen", sharedStore: store))
        #expect(!(await service.isInAnotherGuidesClass(invitedBy: "_rivera", sharedStore: store)),
                "the same guide's new share")
    }

    @Test("Leave's warning counts the keep-alive's unsent save and the sync record's alike")
    func unsentMarksReadsBoth() throws {
        let stack = try AssistantTestSupport.makeStack()
        let record = AssistantSyncRecord(viewContext: stack.viewContext, defaults: AssistantTestSupport.makeDefaults())
        let keepAlive = UnsentChangesKeepAlive(viewContext: stack.viewContext)
        let unsentByKind = AssistantBootstrapper.unsentMarksNow(waitingForShare:otherChanges:keepAlive:syncRecord:)
        let unsent = { unsentByKind($0, 0, $1, $2) }
        #expect(unsent(0, keepAlive, record) == nil)
        #expect(unsent(2, keepAlive, record) == .counted(2))

        let saved = Date()
        record.saved(at: saved)
        #expect(unsent(0, keepAlive, record) == .uncounted, "a save from before a relaunch")
        record.record(.init(isExport: true, start: saved.addingTimeInterval(1), end: saved.addingTimeInterval(2),
                            succeeded: true))
        #expect(unsent(0, keepAlive, record) == nil)

        let mark = CDAttendanceRecord(context: stack.viewContext)
        mark.id = UUID()
        try stack.viewContext.save()
        #expect(!keepAlive.hasUnsentWork, "a new mark is the share step's to count")
        mark.note = "Early pickup"
        try stack.viewContext.save()
        #expect(keepAlive.hasUnsentWork)
        #expect(unsent(0, keepAlive, nil) == .uncounted, "an edit this launch")
    }

    // MARK: - Helpers

    private static func marks(_ count: Int, in stack: CoreDataStack) throws -> [NSManagedObjectID] {
        let records = (0..<count).map { _ in
            let record = CDAttendanceRecord(context: stack.viewContext)
            record.id = UUID()
            return record
        }
        try stack.viewContext.save()
        return records.map(\.objectID)
    }
}

/// Share calls that don't come back until the test answers them.
@MainActor
private final class StuckShare {
    private typealias Call = CheckedContinuation<CDAttendanceStore.ShareAttachResult, Never>
    private var held: [(ids: [NSManagedObjectID], call: Call)] = []

    var inFlight: Int { held.count }

    var attempt: AssistantShareAttacher.Attempt {
        { [self] ids, _, _ in
            await withCheckedContinuation { held.append((ids, $0)) }
        }
    }

    /// Every call comes back, every mark in.
    func answerAll() {
        let waiting = held
        held = []
        for call in waiting { call.call.resume(returning: .init(left: [])) }
    }
}

/// The watchdog's wait, ended when the test says.
@MainActor
private final class ManualWatchdog {
    private var fired = false

    var sleep: AssistantShareAttacher.Sleep {
        { [self] _ in
            while !fired { try await Task.sleep(for: .milliseconds(5)) }
        }
    }

    func fire() { fired = true }
}
