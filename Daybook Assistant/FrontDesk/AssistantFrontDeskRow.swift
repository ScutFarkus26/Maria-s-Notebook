import SwiftUI

/// The front-desk email's line in the bottom bar.
///
/// The front desk needs the day's attendance by the guide's due time (9:00
/// unless the guide changes it). Until it goes:
/// - once everyone's marked, **Email the Front Desk**;
/// - from half an hour before the due time, even with children still
///   unmarked, **Close Arrival & Email**, which marks them absent (after
///   asking, naming them) and opens the email in one step, with "Due 9:00 AM"
///   under it, as the bar's one big button (`AssistantPrimaryButton`);
/// - after the due time, the same in amber, saying it's late.
///
/// Once anyone has sent it (here, on another assistant's phone or the
/// guide's), who sent it first and when, marked "(late)" after the due time,
/// and when it went again, with Send Again. While a tapped reminder waits for
/// iCloud, "Checking whether it's already been sent…".
///
/// Only when the guide has set the email up in the notebook, and never on a
/// day off or a day ahead. When the guide picked ParentLocker instead, the
/// ParentLocker line takes its place (`AssistantParentLockerRow`), with Send
/// Now for the day on screen.
struct AssistantFrontDeskRow: View {
    let viewModel: AssistantAttendanceViewModel
    /// The bar's big button place is taken (the Undo's line, Close Arrival &
    /// Send): this row's action stays small (`AssistantCompactActionButton`).
    var primaryTaken = false
    let onSend: () -> Void
    /// Close arrival (asking first), then open the email.
    let onCloseAndSend: () -> Void
    /// Opens the ParentLocker sign-in, which the bar holds (one sheet for
    /// its Close Arrival & Send and this line).
    var onParentLockerSignIn: () -> Void = {}
    @Environment(AssistantBootstrapper.self) private var bootstrapper
    @Environment(\.assistantShortScreen) private var shortScreen

    /// Bumped at the moments the line changes, to redraw it then.
    @State private var changes = 0
    @State private var isSendingNow = false
    /// What another day's Send Now came to, when it didn't go (L1).
    @State private var sendNowMessage: (day: Date, text: String)?
    /// Send Now's question waiting for her yes, with the day it's about:
    /// children unmarked (M4), or another day, whose send replaces what the
    /// office has for it (bug hunt 2026-10-20, #17).
    @State private var asked: AssistantParentLockerSendStep.Question?
    /// Bumped when the missed day's line is put away or sent, to read it again.
    @State private var missedDayChanges = 0

    private var frontDesk: AssistantFrontDesk { viewModel.frontDesk }
    private var deadlineMinutes: Int { frontDesk.deadlineMinutes }

    /// Due, late or neither, by the clock now.
    private var urgency: AttendanceEmailLog.Urgency {
        _ = changes
        return AttendanceEmailLog.urgency(for: viewModel.date, deadlineMinutes: deadlineMinutes)
    }

    var body: some View {
        if frontDesk.offersParentLocker(by: viewModel), let sync = bootstrapper.parentLockerForScreens {
            parentLockerRow(sync)
        } else if frontDesk.isOffered(by: viewModel) {
            content(urgency: urgency)
                .animation(.smooth(duration: 0.3), value: frontDesk.latestSend)
                // Redrawn only at the two moments the line changes: half an
                // hour before the due time, and at it. Not an explicit
                // TimelineView: once both moments had passed (every day after
                // the due time, and every past day) it redrew the bar every
                // frame, 8–10% CPU on an idle grid (2026-10-10).
                .task(id: frontDesk.changeTimes(on: viewModel.date)) {
                    for time in Self.changesAhead(frontDesk.changeTimes(on: viewModel.date), now: Date()) {
                        guard (try? await Task.sleep(for: .seconds(time.timeIntervalSinceNow))) != nil else { return }
                        changes += 1
                    }
                }
        }
    }

    /// The change moments still ahead of `now`: none once the due time has
    /// passed, so the line then waits for nothing.
    static func changesAhead(_ times: [Date], now: Date) -> [Date] {
        times.filter { $0 > now }
    }

    /// A tapped reminder is waiting for iCloud before it opens anything,
    /// and the day on screen is the one it's for (#14).
    private var isChecking: Bool { frontDesk.isCheckingForSend && viewModel.isToday }

    static let checkingText = "Checking whether it's already been sent…"

    /// In the buttons' place while a tapped reminder waits for iCloud.
    static var checkingLine: some View {
        HStack(spacing: 6) {
            ProgressView()
                .controlSize(.small)
            Text(checkingText)
                .foregroundStyle(.secondary)
        }
        .font(.footnote)
        .accessibilityElement(children: .combine)
        .transition(.opacity)
    }

    @ViewBuilder
    private func content(urgency: AttendanceEmailLog.Urgency) -> some View {
        VStack(spacing: 4) {
            if isChecking {
                Self.checkingLine
            } else if frontDesk.latestSend != nil, let sends = frontDesk.daySends {
                sentLine(sends)
                // Marks changed since it went: sending the update is the next
                // thing to do, so it's a real button (audit 2026-12-04, item 4).
                if frontDesk.changes != nil {
                    actionButton("Send an Update", systemImage: "envelope.fill", tint: nil, action: onSend)
                }
            } else if viewModel.unmarkedCount == 0 {
                buttonAndDueLine("Email the Front Desk", urgency: urgency, action: onSend)
            } else if frontDesk.offersCloseAndEmail(by: viewModel) {
                buttonAndDueLine("Close Arrival & Email", urgency: urgency, action: onCloseAndSend)
            }
            if let error = frontDesk.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    /// The email's button, the bar's one big button (audit 2026-12-04, item
    /// 2), with the due time under it; on an SE beside it, so the grid's last
    /// row stays in sight. While the bar's big place is taken (the Undo's
    /// line), the small capsule with the due time beside it. Stacked when
    /// the text is too large for one line.
    @ViewBuilder
    private func buttonAndDueLine(
        _ title: String, urgency: AttendanceEmailLog.Urgency, action: @escaping () -> Void
    ) -> some View {
        if primaryTaken || shortScreen {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    sendButton(title, urgency: urgency, action: action)
                    dueLine(urgency, short: true)
                }
                VStack(spacing: 4) {
                    sendButton(title, urgency: urgency, action: action)
                    dueLine(urgency, short: false)
                }
            }
        } else {
            VStack(spacing: 4) {
                sendButton(title, urgency: urgency, action: action)
                dueLine(urgency, short: false)
            }
        }
    }

    /// The big button, or the small one while the big place is taken.
    @ViewBuilder
    private func actionButton(
        _ title: String, systemImage: String, tint: Color?, action: @escaping () -> Void
    ) -> some View {
        if primaryTaken {
            AssistantCompactActionButton(title, systemImage: systemImage, tint: tint, action: action)
        } else {
            AssistantPrimaryButton(title, systemImage: systemImage, tint: tint, action: action)
        }
    }

    private func sendButton(
        _ title: String, urgency: AttendanceEmailLog.Urgency, action: @escaping () -> Void
    ) -> some View {
        let tint: Color? = isOverdue(urgency) ? Color.lateAmber : nil
        return actionButton(title, systemImage: "envelope.fill", tint: tint, action: action)
        .contextMenu {
            Button("Mark as Sent", systemImage: "checkmark.circle") {
                frontDesk.recordSend(confirmedByHand: true)
            }
        }
        .accessibilityHint("Opens today's attendance email, ready to send. Touch and hold to mark it sent.")
        .transition(.opacity)
    }

    /// When it's due, or that it's late. `short` is the version beside the
    /// button ("Due 9:00 AM", "Late · due 9:00 AM").
    @ViewBuilder
    private func dueLine(_ urgency: AttendanceEmailLog.Urgency, short: Bool) -> some View {
        switch urgency {
        case .none:
            EmptyView()
        case .due(let deadline):
            let time = deadline.formatted(date: .omitted, time: .shortened)
            Text(short ? "Due \(time)" : "Due at the front desk by \(time)")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize()
        case .overdue(let deadline):
            let time = deadline.formatted(date: .omitted, time: .shortened)
            Text(short ? "Late · due \(time)" : "Late: it was due by \(time)")
                .font(.footnote.weight(.medium))
                .foregroundStyle(Color.lateAmber)
                .fixedSize()
        }
    }

    private func isOverdue(_ urgency: AttendanceEmailLog.Urgency) -> Bool {
        if case .overdue = urgency { return true }
        return false
    }

    /// "Emailed 8:42 AM by Sarah", "Sent to ParentLocker 8:47 AM by you",
    /// "… · sent again 10:15 AM": who and when from the day's first send
    /// (bug hunt 2026-10-20, #15).
    ///
    /// Once marks have changed since it went, that comes first: "2 changes
    /// since 9:02 AM · Send an update" (domain-logic review R18).
    private func summary(of sends: AttendanceEmailLog.DaySends) -> String {
        if let changes = frontDesk.changes { return changes.line(for: viewModel.date) }
        let name = sends.first.senderName(
            viewerRole: .assistant,
            myRecordName: ClassroomIdentity.currentUserRecordName,
            myName: ClassroomIdentity.displayName,
            guideName: bootstrapper.guideName,
            names: viewModel.names
        )
        return sends.summary(senderName: name, for: viewModel.date, deadlineMinutes: deadlineMinutes)
    }

    private func sentLine(_ sends: AttendanceEmailLog.DaySends) -> some View {
        let summary = summary(of: sends)
        return Menu {
            Button("Send Again", systemImage: "envelope", action: onSend)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: frontDesk.changes == nil ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(frontDesk.changes == nil ? .green : .orange)
                Text("Front desk: \(summary)")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                AssistantMenuChevron()
            }
            .font(.footnote)
        }
        .accessibilityHint("Opens Send Again")
        .transition(.opacity)
    }
}

// MARK: - ParentLocker

extension AssistantFrontDeskRow {

    /// The status line and Send Now. The engine's status is today's, so
    /// another day shows only whether it was sent, and what its Send Now
    /// came to when it didn't go.
    fileprivate func parentLockerRow(_ sync: ParentLockerSync) -> some View {
        Group {
            if isChecking {
                Self.checkingLine
            } else {
                if let missed = missedDay { missedDayLine(missed, sync: sync) }
                AssistantParentLockerRow(
                    status: viewModel.isToday ? sync.status : ParentLockerStatus(state: .idle),
                    sentSummary: frontDesk.latestSend == nil ? nil : frontDesk.daySends.map(summary(of:)),
                    isSignedIn: !sync.needsSignIn,
                    isSending: isSendingNow || sync.status.state == .sending,
                    offersSend: frontDesk.offersParentLockerSend(by: viewModel),
                    sendNowMessage: sendNowMessage.flatMap {
                        AppCalendar.shared.isDate($0.day, inSameDayAs: viewModel.date) ? $0.text : nil
                    },
                    primaryTaken: primaryTaken,
                    isToday: viewModel.isToday,
                    onSendNow: { sendNow(sync) },
                    onSignIn: onParentLockerSignIn
                )
            }
        }
        .animation(.smooth(duration: 0.3), value: frontDesk.latestSend)
        // The sync records the day's send itself: the line reads it again
        // after each run that reached ParentLocker.
        .onChange(of: sync.status.lastSyncAt) { frontDesk.load(viewModel.date) }
        .confirmationDialog(
            AssistantParentLockerSendStep.question(unmarked: unmarkedAsked?.unmarked ?? []),
            isPresented: Binding(get: { unmarkedAsked != nil }, set: { if !$0, unmarkedAsked != nil { asked = nil } }),
            titleVisibility: .visible,
            presenting: unmarkedAsked
        ) { question in
            Button("Send the Others") { answer(question, sync) }
        } message: { question in
            Text(AssistantParentLockerSendStep.questionMessage(unmarked: question.unmarked))
        }
        .alert(
            dayAsked.map { ParentLockerStatus.otherDaySendTitle(for: $0.day) } ?? "",
            isPresented: Binding(get: { dayAsked != nil }, set: { if !$0, dayAsked != nil { asked = nil } }),
            presenting: dayAsked
        ) { question in
            Button("Send") { answer(question, sync) }
            Button("Cancel", role: .cancel) {}
        } message: { question in
            Text(ParentLockerStatus.otherDaySendMessage(unmarked: question.unmarked))
        }
    }

    /// A day whose send this phone still owed when a new day dropped it, to
    /// say so on today's screen (`ParentLockerNudge`). Not on a phone that
    /// can't mark, and not once that day reads as sent, when only the whole
    /// day was owed.
    fileprivate var missedDay: (day: Date, hadSend: Bool)? {
        _ = missedDayChanges
        guard viewModel.isToday, viewModel.canMark, let missed = ParentLockerNudge.missedDay() else { return nil }
        let sentNow = AttendanceEmailLog.channels(on: missed.day, in: viewModel.context)
            .contains(AttendanceSendMethod.parentLocker.rawValue)
        return ParentLockerNudge.showsMissedDay(missed, sentNow: sentNow, today: Date()) ? missed : nil
    }

    fileprivate func missedDayLine(_ missed: (day: Date, hadSend: Bool), sync: ParentLockerSync) -> some View {
        AssistantMissedDayLine(
            day: missed.day, hadSend: missed.hadSend,
            message: sendNowMessage.flatMap {
                AppCalendar.shared.isDate($0.day, inSameDayAs: missed.day) ? $0.text : nil
            },
            isSending: isSendingNow || sync.status.state == .sending,
            onSend: {
                let step = AssistantParentLockerSendStep.first(
                    on: missed.day, isToday: false, unmarkedConfirmed: false, sync: sync
                )
                run(step, on: missed.day, isToday: false, sync: sync)
            },
            onDismiss: {
                ParentLockerNudge.clearMissedDay()
                missedDayChanges += 1
            }
        )
    }

    /// The question waiting, when it's about children unmarked (M4).
    private var unmarkedAsked: AssistantParentLockerSendStep.Question? {
        guard let asked, case .ask = asked.step else { return nil }
        return asked
    }

    /// The question waiting, when it's about sending another day (#17).
    private var dayAsked: AssistantParentLockerSendStep.Question? {
        guard let asked, case .confirmDay = asked.step else { return nil }
        return asked
    }

    /// Send Now (and Send to ParentLocker): the whole class for the day on
    /// screen. With children unmarked it asks first, naming them (bug hunt
    /// 2026-10-13 afternoon, M4). Not signed in, today's send waits for the
    /// sign-in, which opens in the same tap (L6); another day's only opens it.
    /// Another day's send, signed in, always asks first, naming anyone
    /// unmarked there: it replaces what the office has for that day (bug hunt
    /// 2026-10-20, #17).
    fileprivate func sendNow(_ sync: ParentLockerSync) {
        let day = viewModel.date, isToday = viewModel.isToday
        run(
            AssistantParentLockerSendStep.first(on: day, isToday: isToday, unmarkedConfirmed: false, sync: sync),
            on: day, isToday: isToday, sync: sync
        )
    }

    /// Her yes to `question`: the day it asked about, wherever the grid has
    /// gone since.
    fileprivate func answer(_ question: AssistantParentLockerSendStep.Question, _ sync: ParentLockerSync) {
        run(question.answered(sync: sync), on: question.day, isToday: question.isToday, sync: sync)
    }

    fileprivate func run(_ step: AssistantParentLockerSendStep, on day: Date, isToday: Bool, sync: ParentLockerSync) {
        switch step {
        case .ask, .confirmDay:
            asked = AssistantParentLockerSendStep.Question(day: day, isToday: isToday, step: step)
            return
        case .signIn:
            onParentLockerSignIn()
            return
        case .sendAfterSignIn:
            onParentLockerSignIn()
        case .send:
            break
        }
        sendNowMessage = nil
        isSendingNow = true
        Task {
            let status = await sync.sendNow(day: day)
            isSendingNow = false
            // The line is today's: another day's Send Now says here how it went.
            let message = isToday ? nil : AssistantParentLockerRow.pastDayMessage(after: status)
            if let message { sendNowMessage = (day, message) }
            // The missed day sent: its line goes.
            if message == nil, !isToday, let missed = ParentLockerNudge.missedDay(),
               AppCalendar.shared.isDate(missed.day, inSameDayAs: day), status.state != .waitingForSignIn {
                ParentLockerNudge.clearMissedDay()
                missedDayChanges += 1
            }
            // The day on screen now, which she may have stepped away from.
            frontDesk.load(viewModel.date)
        }
    }
}
