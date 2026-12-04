import SwiftUI

/// ParentLocker's line in the bottom bar, in the front-desk email's place
/// when the guide picked ParentLocker: the shared status line ("Sent to
/// ParentLocker 8:47 AM by Sarah · up to date"), which opens a menu with
/// Send Now, Sign In when this iPhone isn't signed in, and a line for each
/// child the sync left alone. The words are the engine's
/// (`ParentLockerStatus`), so both apps say the same thing.
///
/// With everyone marked and today not sent, there's no Close Arrival to
/// send it, so **Send to ParentLocker** is offered instead, as Email the
/// Front Desk is. On an iPhone that isn't signed in, the one tap asks for
/// today's send and opens the sign-in; the send goes once she signs in (bug
/// hunt 2026-10-13 afternoon, L6). Another day has only the menu's Send Now,
/// which asks first (bug hunt 2026-10-20, #17).
struct AssistantParentLockerRow: View {
    let status: ParentLockerStatus
    /// The day's send as `AttendanceEmailLog.Send.summary` words it; nil
    /// before anyone has sent the day.
    let sentSummary: String?
    let isSignedIn: Bool
    let isSending: Bool
    /// Everyone's marked and nobody has sent the day: offer the send.
    var offersSend = false
    /// What the last Send Now of another day came to, when it didn't go (L1).
    var sendNowMessage: String?
    /// The bar's big button place is taken (the Undo's line, Close Arrival &
    /// Send): this row's action stays small.
    var primaryTaken = false
    /// The day on screen is today: only today's trouble gets a button of its
    /// own; another day's stays in the line's menu.
    var isToday = true
    let onSendNow: () -> Void
    let onSignIn: () -> Void
    @Environment(\.assistantShortScreen) private var shortScreen

    /// Shown when the status has nothing to say yet: a past day not sent, or
    /// today between arrival closing and the send.
    static let notSentLine = "Not sent to ParentLocker yet"

    /// What needs her now, as a real button (Assistant audit 2026-12-04,
    /// item 4), rather than a grey line she has to know to tap.
    enum Action: Equatable {
        /// Everyone's marked and the day isn't sent: Send to ParentLocker.
        case send
        /// This iPhone isn't signed in (or ParentLocker wants it to sign in again).
        case signIn
        /// The last send didn't go: Send Again.
        case sendAgain

        var title: String {
            switch self {
            case .send: "Send to ParentLocker"
            case .signIn: "Sign In to ParentLocker"
            case .sendAgain: "Send Again"
            }
        }

        var systemImage: String {
            switch self {
            case .send, .sendAgain: "paperplane.fill"
            case .signIn: "person.crop.circle"
            }
        }
    }

    /// The row's button, if anything needs her: the send on offer first,
    /// then (today only) a sign-in ParentLocker needs, then a send that
    /// didn't go.
    static func action(
        offersSend: Bool, status: ParentLockerStatus, isSignedIn: Bool, isSending: Bool, isToday: Bool
    ) -> Action? {
        if offersSend { return .send }
        guard isToday, !isSending else { return nil }
        switch status.state {
        case .signedOut, .waitingForSignIn, .passwordRefused, .needsYou:
            return isSignedIn ? nil : .signIn
        case .retrying, .gaveUp, .notSentYet, .pageChanged, .refused:
            return isSignedIn ? .sendAgain : .signIn
        default:
            return nil
        }
    }

    /// "1 child needs a look", "3 children need a look".
    static func problemsTitle(count: Int) -> String {
        count == 1 ? "1 child needs a look" : "\(count) children need a look"
    }

    var body: some View {
        let shown = Self.shownStatus(offersSend: offersSend, status: status)
        let action = Self.action(
            offersSend: offersSend, status: status, isSignedIn: isSignedIn, isSending: isSending, isToday: isToday
        )
        VStack(spacing: 4) {
            if let action, Self.actionBesideLine(action, primaryTaken: primaryTaken, shortScreen: shortScreen) {
                // Sign In or Send Again where the bar has no height to spare:
                // a small button beside the line, as tall as the line was.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { statusLine(shown); actionButton(action) }
                    VStack(spacing: 4) { statusLine(shown); actionButton(action) }
                }
            } else if let action {
                statusLine(shown)
                actionButton(action)
            } else if !shown.problems.isEmpty {
                statusLine(shown)
                problemsButton(shown.problems)
            } else {
                statusLine(shown)
            }
            if let sendNowMessage {
                Text(sendNowMessage)
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
                    .transition(.opacity)
            }
        }
        .transition(.opacity)
    }

    /// The status the line shows. Beside Send to ParentLocker, "Attendance
    /// goes to ParentLocker when arrival closes" would point at a Close
    /// Arrival that isn't there (everyone's marked), and "Everyone's marked.
    /// Send it to ParentLocker." at the button right above it, so it says
    /// nothing (bug hunt 2026-10-13 afternoon, M2); the children's lines stay.
    static func shownStatus(offersSend: Bool, status: ParentLockerStatus) -> ParentLockerStatus {
        guard offersSend, status.state == .waitingForArrival || status.state == .readyToSend else { return status }
        return ParentLockerStatus(state: .idle, problems: status.problems, lastSyncAt: status.lastSyncAt)
    }

    /// Whether the status line shows: always, except beside Send to
    /// ParentLocker with nothing to say.
    static func showsStatusMenu(offersSend: Bool, status: ParentLockerStatus, sentSummary: String?) -> Bool {
        let shown = shownStatus(offersSend: offersSend, status: status)
        return !offersSend || shown.line(sentSummary: sentSummary) != nil || !shown.problems.isEmpty
    }

    /// What a Send Now of another day says when it didn't go, or found
    /// something it couldn't send (bug hunt 2026-10-13 afternoon, L1): the
    /// line is today's, so without this it said nothing. Nil when it went,
    /// which the line shows ("Sent to ParentLocker 8:47 AM by you").
    static func pastDayMessage(after status: ParentLockerStatus) -> String? {
        switch status.state {
        case .upToDate, .idle, .off, .sending, .waitingForArrival: status.problems.first
        default: status.message ?? status.problems.first
        }
    }

    /// The big button, or the small capsule while the bar's big place is taken.
    @ViewBuilder
    private func actionButton(_ action: Action) -> some View {
        let run = action == .signIn ? onSignIn : onSendNow
        Group {
            if primaryTaken || Self.actionBesideLine(action, primaryTaken: primaryTaken, shortScreen: shortScreen) {
                AssistantCompactActionButton(action.title, systemImage: action.systemImage, action: run)
            } else {
                AssistantPrimaryButton(action.title, systemImage: action.systemImage, action: run)
            }
        }
        .disabled(isSending && action != .signIn)
        .accessibilityHint(Self.hint(for: action, isSignedIn: isSignedIn))
    }

    /// Whether the action is a small button beside the status line rather
    /// than the big one under it: Sign In and Send Again used to live in the
    /// line's menu, so where the bar has no height to spare (its big place
    /// taken, or an SE's short screen) they take no new row. Send to
    /// ParentLocker stays the big button: it replaced a button of its own.
    static func actionBesideLine(_ action: Action, primaryTaken: Bool, shortScreen: Bool) -> Bool {
        action != .send && (primaryTaken || shortScreen)
    }

    /// The shared status line and its menu, unless there's nothing to say
    /// beside Send to ParentLocker.
    @ViewBuilder
    private func statusLine(_ shown: ParentLockerStatus) -> some View {
        if Self.showsStatusMenu(offersSend: offersSend, status: status, sentSummary: sentSummary) {
            statusMenu(shown)
        }
    }

    static func hint(for action: Action, isSignedIn: Bool) -> String {
        switch action {
        case .send:
            isSignedIn
                ? "Sends the day's attendance to ParentLocker"
                : "Opens Sign In to ParentLocker, then sends the day's attendance"
        case .signIn: "Opens Sign In to ParentLocker"
        case .sendAgain: "Sends the day's attendance to ParentLocker again"
        }
    }

    /// The children the sync left alone, behind a labeled button rather than
    /// the line's menu.
    private func problemsButton(_ problems: [String]) -> some View {
        Menu {
            // By place, not by words: two children can have the same line
            // (bug hunt 2026-11-05, #25).
            ForEach(Array(problems.enumerated()), id: \.offset) { Text($0.element) }
        } label: {
            HStack(spacing: 6) {
                Label(Self.problemsTitle(count: problems.count), systemImage: "exclamationmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                AssistantMenuChevron()
            }
            .frame(maxWidth: .infinity, minHeight: AssistantPrimaryButton.labelHeightInBorderedButton)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .tint(.orange)
        .accessibilityHint("Lists the children ParentLocker didn't take")
    }

    private func statusMenu(_ status: ParentLockerStatus) -> some View {
        Menu {
            if !status.problems.isEmpty {
                Section {
                    // By place, not by words: two children can have the
                    // same line (bug hunt 2026-11-05, #25).
                    ForEach(Array(status.problems.enumerated()), id: \.offset) { Text($0.element) }
                }
            }
            if isSignedIn {
                Button("Send Now", systemImage: "paperplane", action: onSendNow)
                    .disabled(isSending)
            } else {
                Button("Sign In to ParentLocker…", systemImage: "person.crop.circle", action: onSignIn)
            }
        } label: {
            HStack(spacing: 6) {
                if status.line(sentSummary: sentSummary) != nil {
                    ParentLockerStatusLine(status: status, sentSummary: sentSummary, showsProblems: false)
                        .multilineTextAlignment(.leading)
                } else {
                    Label(Self.notSentLine, systemImage: "paperplane")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                AssistantMenuChevron()
            }
        }
        .accessibilityHint(isSignedIn ? "Opens Send Now" : "Opens Sign In to ParentLocker")
    }
}

#Preview {
    AssistantParentLockerRowPreview()
}

private struct AssistantParentLockerRowPreview: View {
    var body: some View {
        VStack(spacing: 16) {
            AssistantParentLockerRow(
                status: ParentLockerStatus(state: .upToDate), sentSummary: "Sent to ParentLocker 8:47 AM by you",
                isSignedIn: true, isSending: false, onSendNow: {}, onSignIn: {}
            )
            AssistantParentLockerRow(
                status: ParentLockerStatus(state: .signedOut), sentSummary: nil,
                isSignedIn: false, isSending: false, offersSend: true, onSendNow: {}, onSignIn: {}
            )
        }
        .padding()
    }
}
