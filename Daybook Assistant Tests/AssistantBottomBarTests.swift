import Foundation
import Testing
@testable import Daybook_Assistant

/// The bottom bar after the 2026-12-04 audit: one big button for what comes
/// next (item 2), Close Arrival's 10-second countdown with its Undo (item 3),
/// and a real button whenever ParentLocker needs her (item 4).
@Suite("Assistant bottom bar")
@MainActor
struct AssistantBottomBarTests {

    // MARK: - One big button (item 2)

    @Test("The big button is a full tap target")
    func bigButtonHeight() {
        #expect(AssistantPrimaryButton.minHeight >= 44)
        #expect(AssistantPrimaryButton.labelHeightInBorderedButton >= 28)
    }

    // MARK: - The countdown (item 3)

    @Test("The Undo lasts 10 s, well before the guide's backstop")
    func undoWindow() {
        #expect(ParentLockerSync.closeArrivalUndoWindow == 10)
        #expect(ParentLockerSync.closeArrivalUndoWindow * 4 < ParentLockerSync.backstopWait)
    }

    @Test("Whole seconds left, rounded up, never below zero")
    func secondsLeft() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(AssistantUndoCountdown.secondsLeft(until: now.addingTimeInterval(10), now: now) == 10)
        #expect(AssistantUndoCountdown.secondsLeft(until: now.addingTimeInterval(9.2), now: now) == 10)
        #expect(AssistantUndoCountdown.secondsLeft(until: now.addingTimeInterval(0.5), now: now) == 1)
        #expect(AssistantUndoCountdown.secondsLeft(until: now, now: now) == 0)
        #expect(AssistantUndoCountdown.secondsLeft(until: now.addingTimeInterval(-3), now: now) == 0)
    }

    @Test("The countdown's words, on screen and spoken")
    func countdownWords() {
        #expect(AssistantUndoCountdown.line(secondsLeft: 9) == "Sending to ParentLocker in 9…")
        #expect(AssistantUndoCountdown.line(secondsLeft: 0) == "Sending to ParentLocker…")
        #expect(AssistantUndoCountdown.spokenLine(secondsLeft: 10) == "Sending to ParentLocker in 10 seconds")
        #expect(AssistantUndoCountdown.spokenLine(secondsLeft: 1) == "Sending to ParentLocker in 1 second")
        #expect(AssistantUndoCountdown.spokenLine(secondsLeft: 0) == "Sending to ParentLocker")
    }

    @Test("Only a ParentLocker send with its Undo still open counts down; email says what was marked")
    func countdownOnlyForParentLocker() {
        let ends = Date(timeIntervalSince1970: 2_000_000)
        #expect(AssistantArrivalBar.countdownEnd(sendsToParentLocker: true, tappable: true, undoEndsAt: ends) == ends)
        #expect(AssistantArrivalBar.countdownEnd(sendsToParentLocker: false, tappable: true, undoEndsAt: ends) == nil)
        #expect(AssistantArrivalBar.countdownEnd(sendsToParentLocker: true, tappable: false, undoEndsAt: ends) == nil)
        #expect(AssistantArrivalBar.countdownEnd(sendsToParentLocker: true, tappable: true, undoEndsAt: nil) == nil)
        #expect(AssistantArrivalBar.undoLine(marked: 3) == "Marked 3 absent")
    }

    // MARK: - Real buttons when ParentLocker needs her (item 4)

    private func action(
        _ state: ParentLockerStatus.State, signedIn: Bool = true, offersSend: Bool = false,
        sending: Bool = false, today: Bool = true
    ) -> AssistantParentLockerRow.Action? {
        AssistantParentLockerRow.action(
            offersSend: offersSend, status: ParentLockerStatus(state: state),
            isSignedIn: signedIn, isSending: sending, isToday: today
        )
    }

    @Test("Not signed in asks her to sign in")
    func signInButton() {
        #expect(action(.signedOut, signedIn: false) == .signIn)
        #expect(action(.passwordRefused, signedIn: false) == .signIn)
        #expect(action(.waitingForSignIn, signedIn: false) == .signIn)
    }

    @Test("A send that didn't go offers Send Again, or a sign-in first")
    func sendAgainButton() {
        #expect(action(.retrying) == .sendAgain)
        #expect(action(.gaveUp) == .sendAgain)
        #expect(action(.notSentYet) == .sendAgain)
        #expect(action(.gaveUp, signedIn: false) == .signIn)
    }

    @Test("The send on offer comes first; nothing while sending, on a past day, or when all is well")
    func noButton() {
        #expect(action(.gaveUp, offersSend: true) == .send)
        #expect(action(.gaveUp, sending: true) == nil)
        #expect(action(.gaveUp, today: false) == nil)
        #expect(action(.upToDate) == nil)
        #expect(action(.sending) == nil)
    }

    @Test("Each button says what it does")
    func buttonWords() {
        #expect(AssistantParentLockerRow.Action.signIn.title == "Sign In to ParentLocker")
        #expect(AssistantParentLockerRow.Action.sendAgain.title == "Send Again")
        #expect(AssistantParentLockerRow.Action.send.title == "Send to ParentLocker")
        #expect(AssistantParentLockerRow.problemsTitle(count: 1) == "1 child needs a look")
        #expect(AssistantParentLockerRow.problemsTitle(count: 3) == "3 children need a look")
    }
}
