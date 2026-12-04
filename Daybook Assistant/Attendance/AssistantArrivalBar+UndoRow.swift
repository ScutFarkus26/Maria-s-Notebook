import SwiftUI

// The Undo after closing arrival, as the bar shows it: one full-width line
// with a full-size Undo (Assistant audit 2026-12-04, item 3). Close Arrival &
// Send on a phone signed in counts down to the send ("Sending to
// ParentLocker in 9…"); anything else says what it did ("Marked 3 absent").
// Also the class filling up along the bar's top edge.

extension AssistantArrivalBar {

    /// The Undo's line and its button, in the big button's place.
    func undoRow(_ undo: ArrivalUndo) -> some View {
        HStack(spacing: 12) {
            Group {
                if let endsAt = countdownEnd(for: undo) {
                    AssistantUndoCountdown(endsAt: endsAt)
                } else {
                    Text(Self.undoLine(marked: undo.count))
                }
            }
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                performUndo(undo)
            } label: {
                Text("Undo")
                    .font(.body.weight(.semibold))
                    .frame(
                        minWidth: 64,
                        minHeight: shortScreen ? AssistantPrimaryButton.labelHeightInBorderedButton : nil
                    )
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(shortScreen ? .regular : .large)
            .frame(minHeight: AssistantPrimaryButton.minHeight)
            .disabled(!undoTappable)
            .accessibilityHint(undo.stopsSend ? "Puts the marks back and stops the send" : "Puts the marks back")
        }
        .transition(.opacity)
    }

    /// When the send goes, if this Undo counts down to one.
    private func countdownEnd(for undo: ArrivalUndo) -> Date? {
        Self.countdownEnd(
            sendsToParentLocker: undo.sendsToParentLocker, tappable: undoTappable,
            undoEndsAt: bootstrapper.parentLockerForScreens?.undoEndsAt
        )
    }

    private func performUndo(_ undo: ArrivalUndo) {
        // A send taken to run since the bar last drew: it's no Undo's to stop
        // now (review of the 2026-11-05 fixes, W6).
        guard undoTappable else { return }
        let undone = withAnimation(.smooth(duration: 0.3)) {
            let undone = viewModel.returnToArrival(undo: true)
            self.undo = nil
            return undone
        }
        // Only an Undo that went through stops the send: on a day the guide
        // locked meanwhile the absences stand, and the send was gone until
        // his backstop (#24).
        if undone, undo.stopsSend { bootstrapper.parentLockerForScreens?.cancelCloseArrivalSend() }
    }

    /// The Undo's line when nothing counts down: "Marked 3 absent".
    static func undoLine(marked count: Int) -> String {
        "Marked \(count) absent"
    }

    /// When the Undo's countdown ends: only for Close Arrival & Send on a
    /// phone signed in (`sendsToParentLocker`), an Undo that can still be
    /// tapped, and the sync's own end of the Undo, so the numbers never run
    /// apart from the real send. Nil: "Marked 3 absent" instead (email, not
    /// signed in, a send under way).
    static func countdownEnd(sendsToParentLocker: Bool, tappable: Bool, undoEndsAt: Date?) -> Date? {
        guard sendsToParentLocker, tappable else { return nil }
        return undoEndsAt
    }

    /// The class filling up along the bar's top edge: green for here, purple
    /// for left early, gray for absent, nothing yet for the rest.
    @ViewBuilder
    var fillLine: some View {
        let rows = viewModel.rows
        if viewModel.dayOff == nil, !rows.isEmpty {
            let here = rows.count(where: \.isInRoom)
            let gone = rows.count { $0.status == .leftEarly }
            let away = rows.count { $0.status == .absent }
            GeometryReader { proxy in
                let unit = proxy.size.width / CGFloat(rows.count)
                HStack(spacing: 0) {
                    Rectangle().fill(Color.green).frame(width: unit * CGFloat(here))
                    Rectangle().fill(Color.purple).frame(width: unit * CGFloat(gone))
                    Rectangle().fill(Color(.tertiaryLabel)).frame(width: unit * CGFloat(away))
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 3)
            .animation(.smooth(duration: 0.35), value: here)
            .animation(.smooth(duration: 0.35), value: gone)
            .animation(.smooth(duration: 0.35), value: away)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// "Sending to ParentLocker in 9…", counting down to the sync's end of the
/// Undo, then "Sending to ParentLocker…". Only this text redraws each
/// second, never the bar around it: a timeline around the bar once stopped
/// the Close Arrival question from opening and kept the CPU busy. VoiceOver
/// hears it once, as it appears, not every second.
struct AssistantUndoCountdown: View {
    let endsAt: Date
    @State private var now = Date()

    var body: some View {
        let left = Self.secondsLeft(until: endsAt, now: now)
        Text(Self.line(secondsLeft: left))
            .monospacedDigit()
            .contentTransition(.numericText(countsDown: true))
            .animation(.default, value: left)
            .accessibilityLabel(Self.spokenLine(secondsLeft: left))
            .task(id: endsAt) {
                AccessibilityNotification.Announcement(Self.spokenLine(secondsLeft: Self.secondsLeft(
                    until: endsAt, now: Date()
                )) + ". Undo stops it.").post()
                while Self.secondsLeft(until: endsAt, now: Date()) > 0 {
                    // To the next whole second left, so the number turns on time.
                    let remaining = endsAt.timeIntervalSinceNow
                    let step = remaining - floor(remaining - 0.001)
                    guard (try? await Task.sleep(for: .seconds(max(step, 0.05)))) != nil else { return }
                    now = Date()
                }
            }
    }

    /// Whole seconds until `endsAt`, rounded up: 10 right after closing,
    /// 0 once it's passed.
    static func secondsLeft(until endsAt: Date, now: Date) -> Int {
        max(0, Int(ceil(endsAt.timeIntervalSince(now) - 0.001)))
    }

    static func line(secondsLeft: Int) -> String {
        secondsLeft > 0 ? "Sending to ParentLocker in \(secondsLeft)…" : "Sending to ParentLocker…"
    }

    static func spokenLine(secondsLeft: Int) -> String {
        switch secondsLeft {
        case ...0: "Sending to ParentLocker"
        case 1: "Sending to ParentLocker in 1 second"
        default: "Sending to ParentLocker in \(secondsLeft) seconds"
        }
    }
}
