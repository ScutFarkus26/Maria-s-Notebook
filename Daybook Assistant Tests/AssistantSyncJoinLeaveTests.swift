import Foundation
import CoreData
import CloudKit
import Testing
@testable import Daybook_Assistant

extension AssistantIdentitySuites {

    // Bug hunt 2026-10-04, Phase 4: sync that stops for good, Leave that drops
    // unsent marks or hides its reason, being taken out of the class, a join
    // that hangs, and account checks answered out of order.
    @Suite("Assistant sync, joining and leaving")
    @MainActor
    struct AssistantSyncJoinLeaveTests {

        // MARK: - Mirroring stopped

        // Before: the attacher noted the stopped container and nothing else, so
        // only a relaunch sent again and the line read "Sending to iCloud…".
        @Test("A pass that finds mirroring stopped says which stack, once")
        func mirroringStopIsReported() async throws {
            let stack = try AssistantTestSupport.makeStack()
            let share = FakeShare()
            let attacher = AssistantShareAttacher(
                defaults: AssistantTestSupport.makeDefaults(), sleep: share.sleep, attempt: share.attempt
            )
            let told = Told()
            attacher.onMirroringStopped = { told.containers.append($0) }
            let record = CDAttendanceRecord(context: stack.viewContext)
            record.id = UUID()
            #expect(stack.viewContext.safeSave())

            share.stopsMirroringNextAttempt = true
            attacher.attach([record.objectID], container: stack.container, context: stack.viewContext)
            await attacher.waitUntilIdle()
            // Nothing more runs on that stack, so nothing more is reported.
            attacher.flush(container: stack.container, context: stack.viewContext)
            await attacher.waitUntilIdle()

            #expect(told.containers.count == 1)
            #expect(told.containers.first === stack.container)
        }

        // Sync and sharing bug hunt 2026-10-05: a stop reported while the app
        // was starting, failed or leaving was dropped, and marks stalled with
        // nothing said until a relaunch. Now it waits until the app settles.
        @Test("The first stop on the open stack rebuilds it; a second gives up; one while unsettled waits")
        func mirroringStopResponse() {
            let respond = AssistantBootstrapper.mirroringStopResponse
            #expect(respond(true, true, false) == .rebuild)
            #expect(respond(true, true, true) == .giveUp)
            // The app starting, failed or leaving: looked at again once it isn't.
            #expect(respond(true, false, false) == .later)
            #expect(respond(true, false, true) == .later)
            // A stack rebuilt since.
            #expect(respond(false, true, false) == .ignore)
            #expect(respond(false, false, false) == .ignore)
        }

        // 2026-10-22: the share step's calls kept failing on a working
        // network, and only a change of network, which restarts Core Data's
        // upload, moved the marks. The app now restarts the stack itself,
        // once per `stallRebuildWindow` (and since 2026-11-02, once a launch
        // unless a send worked since: `AssistantSyncHoldAndStallTests`).
        @Test("Sending stalled on a usable network rebuilds the stack once per window, while the app is settled")
        func stallResponse() {
            let respond = AssistantBootstrapper.stallResponse
            #expect(respond(true, false, false, false, false) == .rebuild)
            #expect(respond(true, false, true, true, true) == .ignore,
                    "a rebuild didn't help: iCloud is out of reach for now")
            #expect(respond(false, false, false, false, false) == .ignore,
                    "starting, failed, leaving or rebuilding: the attacher tells again")
            #expect(AssistantBootstrapper.stallRebuildWindow == 10 * 60)
        }

        // MARK: - Leave

        // Before: Leave purged at once, whatever hadn't reached the guide.
        @Test("Leave first counts the marks that haven't reached the guide")
        func unsentMarksBeforeLeave() {
            typealias Unsent = AssistantBootstrapper.UnsentMarks
            let unsent = AssistantBootstrapper.unsentMarks
            #expect(unsent(0, 0, false) == nil)
            #expect(unsent(3, 0, false) == .counted(3))
            #expect(unsent(2, 0, true) == .counted(2))
            #expect(unsent(0, 0, true) == .uncounted)
            #expect(Unsent.counted(1).message.hasPrefix("1 mark hasn't reached your guide yet."))
            #expect(Unsent.counted(3).message.hasPrefix("3 marks haven't reached your guide yet."))
            #expect(Unsent.uncounted.message.contains("Wait"))
        }

        // Before: every failure read "Check that this iPhone is online", even
        // "the class hasn't finished arriving" and "several classes".
        @Test("Leave's own reasons show; CloudKit's are translated, also when wrapped")
        func leaveMessages() {
            let message = AssistantClassroomSheet.leaveMessage
            for reason in [ClassroomLeaveError.shareNotReadable, .unclearShare(2), .notSaved] {
                #expect(message(reason) == reason.errorDescription)
            }
            #expect(message(CKError(.networkFailure)) == "Couldn't leave the classroom. "
                + "This device couldn't reach iCloud. Check you're online and try again.")
            let wrapped = NSError(domain: NSCocoaErrorDomain, code: 134_400, userInfo: [
                NSUnderlyingErrorKey: CKError(.notAuthenticated) as NSError
            ])
            #expect(message(wrapped).contains("isn't signed in to iCloud"))
            // Leave waits for marks still going into the share; past its limit
            // it says so, in plain words.
            let stillSending = AssistantLeaveError.stillSending
            #expect(message(stillSending) == stillSending.errorDescription)
            #expect(message(stillSending).contains("Try Leave again"))
        }

        // MARK: - Her name and the account

        @Test("Another account is a different record name; an unknown one isn't")
        func anotherAccount() {
            let another = AssistantNameStore.isAnotherAccount
            #expect(another("_ana", "_rivka"))
            #expect(!another("_ana", "_ana"))
            #expect(!another(nil, "_rivka"))
            #expect(!another("_ana", nil))
            // The stand-in owner name names nobody.
            #expect(!another(CKCurrentUserDefaultName, "_rivka"))
        }

        // Sync and sharing bug hunt 2026-10-05: after an Apple Account change,
        // her row could go under the last account's record name.
        @Test("While an account change is read, a waiting name isn't written")
        func namesWaitForTheAccount() async throws {
            let stack = try AssistantTestSupport.makeStack()
            let context = stack.viewContext
            await AssistantRestockTestSupport.asIdentity("_ana", named: "Ana") {
                AssistantNameStore.writesHeld = true
                defer { AssistantNameStore.writesHeld = false }
                #expect(await !AssistantNameStore.writeWaitingName(in: context, container: nil))
                #expect(context.safeFetch(CDFetchRequest(CDClassroomPerson.self)).isEmpty)
                #expect(!context.hasChanges)
            }
        }

        // Bug hunt 2026-10-09, #5: the mark was taken back only when the next
        // account was already known, which it usually isn't yet. Review: taking
        // it back while the account was still being read lost her rename when the
        // same account came back, since she already had a row.
        @Test("An account read again during her save keeps her new name waiting; another account takes it back")
        func accountChangeDuringHerSave() async throws {
            let stack = try AssistantTestSupport.makeStack()
            let context = stack.viewContext
            let save = { (context: NSManagedObjectContext, _: [NSManagedObject]) -> Bool in context.safeSave() }
            func rename(to name: String, whileSignedInAs account: String?) async {
                // As `AssistantNameStore.save(_:in:)` does: her name on this iPhone first.
                ClassroomIdentity.displayName = name
                let hook = ClassroomNames.LookupHook { ClassroomIdentity.currentUserRecordName = account }
                await ClassroomNames.$zoneLookupHook.withValue(hook) {
                    _ = await AssistantNameStore.setInList(name, in: context, save: save)
                }
                ClassroomIdentity.currentUserRecordName = "_ana"
            }
            await AssistantRestockTestSupport.asIdentity("_ana", named: "Ana") {
                #expect(await AssistantNameStore.setInList("Ana", in: context, save: save))
                let row = context.safeFetch(CDFetchRequest(CDClassroomPerson.self)).first

                await rename(to: "Annie", whileSignedInAs: nil)
                #expect(ClassroomIdentity.nameWaitingAs == .assistant, "the account may come back the same")
                #expect(row?.displayName == "Ana")
                // The same account is read again; then her waiting name goes in.
                #expect(await AssistantNameStore.writeWaitingName(in: context, container: nil))
                #expect(row?.displayName == "Annie")

                await rename(to: "Anya", whileSignedInAs: "_bea")
                #expect(ClassroomIdentity.nameWaitingAs == nil, "nothing waits for another account")
                #expect(row?.displayName == "Annie")
                #expect(context.safeFetch(CDFetchRequest(CDClassroomPerson.self)).count == 1)
            }
        }

        // Review 2026-10-09: an account change nobody saw (it couldn't be read,
        // then the app opened under another) let the last account's name in.
        @Test("Her waiting name goes in only under the account it was typed under; under another it's dropped")
        func waitingNameKeepsItsAccount() async throws {
            let stack = try AssistantTestSupport.makeStack()
            let context = stack.viewContext
            let save = { (context: NSManagedObjectContext, _: [NSManagedObject]) -> Bool in context.safeSave() }
            await AssistantRestockTestSupport.asIdentity("_bea", named: "Bea") {
                #expect(await AssistantNameStore.setInList("Bea", in: context, save: save))
            }
            let bea = context.safeFetch(CDFetchRequest(CDClassroomPerson.self)).first

            // Typed under _ana (no class to write to yet); the app opens under _bea.
            await AssistantRestockTestSupport.asIdentity("_ana", named: "Ana") {
                ClassroomNames.markWaiting(as: .assistant)
                #expect(ClassroomIdentity.nameWaitingFor == "_ana")
                ClassroomIdentity.currentUserRecordName = "_bea"
                #expect(await !AssistantNameStore.writeWaitingName(in: context, container: nil))
                #expect(ClassroomIdentity.nameWaitingAs == nil, "dropped")
                #expect(bea?.displayName == "Bea", "never written into _bea's row")
            }

            // Typed under _ana; it opens under _ana again.
            await AssistantRestockTestSupport.asIdentity("_ana", named: "Ana") {
                ClassroomNames.markWaiting(as: .assistant)
                #expect(await AssistantNameStore.writeWaitingName(in: context, container: nil))
                #expect(ClassroomNames.snapshot(in: context).name(forRecordName: "_ana") == "Ana")
                #expect(ClassroomIdentity.nameWaitingAs == nil)
            }
        }

        // Bug hunt 2026-10-09, #7: a zone lookup that never returned held the
        // name list's gate, so her name never went in until a relaunch.
        @Test("A zone lookup that never returns: her name waits, and the next write isn't held behind it",
              .timeLimit(.minutes(1)))
        func lookupThatNeverReturns() async throws {
            let stack = try AssistantTestSupport.makeStack()
            let context = stack.viewContext
            let released = DispatchSemaphore(value: 0)
            defer { released.signal() }
            let stuck: @Sendable ([NSManagedObjectID]) -> [NSManagedObjectID: String] = { _ in
                released.wait()
                return [:]
            }
            let answering: @Sendable ([NSManagedObjectID]) -> [NSManagedObjectID: String] = { _ in [:] }
            await AssistantRestockTestSupport.asIdentity("_ana", named: "Ana") {
                #expect(await AssistantNameStore.setInList("Ana", in: context) { context, _ in context.safeSave() })
                let row = context.safeFetch(CDFetchRequest(CDClassroomPerson.self)).first
                #expect(row?.displayName == "Ana")

                await ClassroomNames.$zoneLookupOverride.withValue(stuck) {
                    await ClassroomNames.$zoneLookupTimeLimit.withValue(.milliseconds(200)) {
                        _ = await AssistantNameStore.setInList("Annie", in: context) { context, _ in
                            context.safeSave()
                        }
                        #expect(ClassroomIdentity.nameWaitingAs == .assistant, "written once iCloud answers")
                        #expect(row?.displayName == "Ana")
                        // The gate moved on: the next write gets no answer at once.
                        #expect(await !AssistantNameStore.writeWaitingName(in: context, container: nil))
                        #expect(ClassroomNames.lookupOut != nil)
                    }
                }
                released.signal()
                await ClassroomNames.lookupOut?.value
                await ClassroomNames.$zoneLookupOverride.withValue(answering) {
                    #expect(await AssistantNameStore.writeWaitingName(in: context, container: nil))
                }
                #expect(row?.displayName == "Annie")
                #expect(ClassroomIdentity.nameWaitingAs == nil)
                #expect(context.safeFetch(CDFetchRequest(CDClassroomPerson.self)).count == 1)
            }
        }

        // MARK: - Taken out of the class

        // Before: an iPhone taken out of the class kept its membership row and
        // read "No students yet… a minute after you join" for good.
        @Test("A share seen here and now gone with the class means taken out; else not")
        func removedFromClass() throws {
            let removed = AssistantBootstrapper.removedFromClass
            #expect(removed(false, true, false))
            // A new iPhone before the class arrives has no share either.
            #expect(!removed(false, false, false))
            #expect(!removed(true, true, false))
            // The class is still here and its share can't be read yet.
            #expect(!removed(false, true, true))

            let defaults = AssistantTestSupport.makeDefaults()
            let zone = "com.apple.coredata.cloudkit.share.DB5879EF-1C2D-4E5F-8A9B-0C1D2E3F4A5B"
            #expect(!AssistantClassroomLocalState.sawShare(inZone: zone, defaults: defaults))
            AssistantClassroomLocalState.noteShareSeen(inZone: zone, defaults: defaults)
            #expect(AssistantClassroomLocalState.sawShare(inZone: zone, defaults: defaults))
            #expect(!AssistantClassroomLocalState.sawShare(inZone: "another-zone", defaults: defaults))
            // Leave and Rebuild from iCloud forget it with the class.
            AssistantClassroomLocalState.forget(defaults: defaults)
            #expect(!AssistantClassroomLocalState.sawShare(inZone: zone, defaults: defaults))
        }

        // MARK: - Joining

        // Before: "Joining your classroom…" stayed up for as long as CloudKit's
        // accept didn't answer, with no button on the page.
        @Test("A join gives up after its timeout; a later join isn't ended by an earlier one")
        func joinTimeout() throws {
            let stack = try AssistantTestSupport.makeStack()
            let service = ClassroomSharingService(container: stack.container, context: stack.viewContext)
            #expect(ClassroomSharingService.joinTimeout == .seconds(60))

            let first = service.beginJoin()
            #expect(service.isJoining)
            service.joinTimedOut(first)
            #expect(!service.isJoining)
            #expect(service.shareError == ClassroomSharingService.joinTimeoutMessage)

            // She opens the invitation again: the first join's late finish and
            // its timeout leave the second alone.
            let second = service.beginJoin()
            #expect(service.shareError == nil)
            service.endJoin(first)
            service.joinTimedOut(first)
            #expect(service.isJoining)
            service.endJoin(second)
            #expect(!service.isJoining)

            // A join that finished in time isn't timed out afterwards.
            let third = service.beginJoin()
            service.endJoin(third)
            service.joinTimedOut(third)
            #expect(service.shareError == nil)
        }

        // MARK: - Account checks

        // Before: whichever answer came last won, however old; a stale
        // "no account" could land after a fresh "available".
        @Test("An account answer that arrives after a newer check began is dropped")
        func staleAccountAnswer() async {
            let answers = AccountAnswers()
            let bootstrapper = AssistantBootstrapper(fetchAccountStatus: { try await answers.next() })
            let first = Task { await bootstrapper.refreshAccountStatus() }
            #expect(await waitUntil { answers.waiting == 1 })
            let second = Task { await bootstrapper.refreshAccountStatus() }
            #expect(await waitUntil { answers.waiting == 2 })

            answers.answer(1, with: .available)
            await second.value
            #expect(bootstrapper.accountStatus == .available)
            answers.answer(0, with: .noAccount)
            await first.value
            #expect(bootstrapper.accountStatus == .available)
        }
    }
}

/// What a hook was told.
@MainActor
private final class Told {
    var containers: [NSPersistentCloudKitContainer] = []
}

/// Account checks that answer when a test says, in any order.
@MainActor
private final class AccountAnswers {
    private var continuations: [CheckedContinuation<CKAccountStatus, any Error>] = []
    private(set) var waiting = 0

    func next() async throws -> CKAccountStatus {
        try await withCheckedThrowingContinuation { continuation in
            continuations.append(continuation)
            waiting += 1
        }
    }

    func answer(_ index: Int, with status: CKAccountStatus) {
        continuations[index].resume(returning: status)
    }
}

// Bug hunt 2026-10-20, the rules behind sync and joining: the class store's
// own failed setup decides a rebuild (#9), another guide's invitation is
// refused while in a class (#11), Leave counts a save from before a relaunch
// (#12), a rebuild keeps the join screen or the sample up (#22), the sample
// doesn't reopen over a join (#21), and a download waits for a joined phone's
// membership (#13).
@Suite("Assistant joining rules")
@MainActor
struct AssistantJoinRulesTests {

    // MARK: - #9 The class store's failed setup

    private func setup(failedFor error: NSError?, at start: Date = Date()) -> AssistantFilingHold.Event {
        AssistantFilingHold.Event(
            type: .setup, succeeded: false, killedDelegate: false, start: start, storeIdentifier: "shared",
            accountUnavailable: error.map(AssistantFilingHold.isAccountUnavailable) ?? false
        )
    }

    @Test("A setup that failed for the account is noted once, and stays noted after the store syncs")
    func accountSetupFailureIsSticky() {
        let hold = AssistantFilingHold()
        let told = Count()
        hold.onSetupFailedForAccount = { told.count += 1 }
        let failedAt = Date()
        let noAccount = NSError(domain: NSCocoaErrorDomain, code: 134_400, userInfo: [
            NSUnderlyingErrorKey: CKError(.notAuthenticated) as NSError
        ])
        hold.follow(setup(failedFor: noAccount, at: failedAt))
        hold.follow(setup(failedFor: noAccount, at: failedAt.addingTimeInterval(1)))
        #expect(hold.setupFailedForAccount)
        #expect(told.count == 1)

        // The account arrives and an import works, but the container still
        // can't share: filing waits for the rebuilt stack (2026-11-03 #2).
        hold.follow(.init(
            type: .import, succeeded: true, killedDelegate: false,
            start: failedAt.addingTimeInterval(2), storeIdentifier: "shared"
        ))
        #expect(hold.stopReason != nil)
        #expect(hold.setupFailedForAccount)
    }

    @Test("A setup that failed for the network isn't the account's")
    func networkSetupFailureIsNot() {
        let hold = AssistantFilingHold()
        hold.follow(setup(failedFor: CKError(.networkUnavailable) as NSError))
        hold.follow(setup(failedFor: nil))
        #expect(hold.stopReason != nil, "it still holds filing")
        #expect(!hold.setupFailedForAccount)
        let wrapped = NSError(domain: NSCocoaErrorDomain, code: 134_060, userInfo: [
            NSUnderlyingErrorKey: CKError(.accountTemporarilyUnavailable) as NSError
        ])
        #expect(AssistantFilingHold.isAccountUnavailable(wrapped))
        #expect(!AssistantFilingHold.isAccountUnavailable(CKError(.networkFailure) as NSError))
    }

    @Test("A failed setup rebuilds once the account is available; again soon after, it gives up")
    func failedSetupRebuild() {
        let response = AssistantBootstrapper.failedSetupResponse
        #expect(response(true, .available, false) == .rebuild)
        #expect(response(true, .available, true) == .giveUp, "the rebuilt stack failed too, soon after")
        #expect(response(true, .noAccount, false) == .ignore, "not before the account's here")
        #expect(response(true, nil, false) == .ignore)
        #expect(response(false, .available, false) == .ignore)
    }

    // MARK: - #11 Another guide's invitation

    @Test("An invitation from another guide is refused while in a class; one that can't be told isn't")
    func anotherGuidesInvitation() {
        let another = ClassroomSharingService.isAnotherGuide
        #expect(another("_rivera", "_cohen"))
        #expect(!another("_rivera", "_rivera"), "the same guide's new share")
        #expect(!another("unknown", "_cohen"), "no owner written")
        #expect(!another("", "_cohen"))
        #expect(!another("_rivera", nil))
        #expect(!another("_rivera", CKCurrentUserDefaultName))
        let message = ClassroomJoinRefusal.alreadyInAClass.message
        #expect(message == "You're already in a class. Leave it in Classroom first, then open the new invitation.")
    }

    // MARK: - #12 Leave after a relaunch

    @Test("A save with no upload begun after it counts as unsent, across a relaunch")
    func saveBeforeRelaunchIsUnsent() throws {
        let stack = try AssistantTestSupport.makeStack()
        let defaults = AssistantTestSupport.makeDefaults()
        let before = AssistantSyncRecord(viewContext: stack.viewContext, defaults: defaults)
        let start = Date()
        before.record(.init(isExport: true, start: start, end: start.addingTimeInterval(2), succeeded: true))
        before.saved(at: start.addingTimeInterval(5))
        #expect(before.hasUnsentSave)

        // The app is closed and opened again: the keep-alive starts empty,
        // the record doesn't.
        let after = AssistantSyncRecord(viewContext: stack.viewContext, defaults: defaults)
        #expect(after.hasUnsentSave)
        #expect(AssistantBootstrapper.unsentMarks(waitingForShare: 0, unsentSave: after.hasUnsentSave) == .uncounted)

        after.record(.init(isExport: true, start: start.addingTimeInterval(6), end: start.addingTimeInterval(8),
                           succeeded: true))
        #expect(!after.hasUnsentSave)
    }

    // MARK: - #22, #21, #13 The screen during a rebuild

    @Test("A rebuild shows Starting only on a phone that has joined")
    func rebuildScreen() {
        let starting = AssistantBootstrapper.rebuildShowsStarting
        #expect(starting(true, false, false), "in the class")
        #expect(!starting(false, false, false), "the join screen stays, with its page")
        #expect(!starting(true, false, true), "the Sample Class stays")
        #expect(starting(false, true, false), "a download waiting for its membership")
    }

    @Test("The Sample Class reopens on the join screen, but not over a join")
    func sampleReopens() {
        let reopens = AssistantBootstrapper.reopensSample
        #expect(reopens(true, false))
        #expect(!reopens(true, true))
        #expect(!reopens(false, false))
    }

    @Test("A phone that saw its class's share was in a class; Leave and Rebuild forget it")
    func wasInAClass() {
        let defaults = AssistantTestSupport.makeDefaults()
        #expect(!AssistantClassroomLocalState.wasInAClass(defaults: defaults))
        AssistantClassroomLocalState.noteShareSeen(inZone: "com.apple.coredata.cloudkit.share.ABC", defaults: defaults)
        #expect(AssistantClassroomLocalState.wasInAClass(defaults: defaults))
        AssistantClassroomLocalState.forget(defaults: defaults)
        #expect(!AssistantClassroomLocalState.wasInAClass(defaults: defaults))
    }

    @Test("The account is asked again only while it's unknown and the join screen may show")
    func accountRetryRule() {
        let retries = { AssistantBootstrapper.retriesAccountCheck(status: $0, joinScreenMayShow: $1) }
        #expect(retries(nil, true))
        #expect(retries(.couldNotDetermine, true))
        #expect(!retries(.available, true))
        #expect(!retries(.noAccount, true), "a known problem is shown, not asked about")
        #expect(!retries(nil, false), "in a class")
    }
}

@MainActor
private final class Count {
    var count = 0
}
