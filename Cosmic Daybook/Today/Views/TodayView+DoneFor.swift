// TodayView+DoneFor.swift
// Done for the Morning and Done for the Day on Today (plan "Done for the
// morning"): the Mac's toolbar menu, the + menu's items on iPad and iPhone,
// File's two commands, the sheet that asks first, and the toast's Undo. The
// rules and the move are `TodayDoneFor`'s.

import CoreData
import SwiftUI

extension TodayView {

    // MARK: - When

    /// Today, on a school day: the only day the two buttons show.
    var showsDoneFor: Bool {
        AppCalendar.shared.isDateInToday(viewModel.date) && !isNonSchoolDaySync(Date())
    }

    /// Up next's ledger for this notebook (the Sample Class's own there).
    private var doneForLedger: UpNextLedger { viewModel.upNext.ledger.withRecords(in: viewContext) }

    /// Today's timing day: the running list's, else read from Schedules.
    private func doneForTimingDay(now: Date) -> UpNextTimingDay? {
        viewModel.upNext.lastRunningList.days.first { AppCalendar.shared.isDate($0.day, inSameDayAs: now) }
            ?? UpNextTimingDays.days(from: now, count: 1, ledger: doneForLedger, in: viewContext).first
    }

    /// Whether Done for the Morning is still on offer: before the afternoon
    /// starts (the end of lunch), and not done already.
    func offersDoneForMorning(now: Date = Date()) -> Bool {
        guard showsDoneFor, !doneForLedger.morningOver(on: now) else { return false }
        let minute = MeetingTime.nowMinute(on: now, now: now) ?? 0
        let start = viewModel.upNext.lastRunningList.days.first.map(TodayDoneFor.afternoonStart)
            ?? ScheduleDayHalf.noon
        return minute < start
    }

    // MARK: - Buttons

    /// The two items, for the Mac's toolbar menu and the + menu.
    @ViewBuilder
    var doneForMenuItems: some View {
        if showsDoneFor {
            Button {
                askDoneFor(.morning)
            } label: {
                Label("Done for the Morning…", systemImage: "sun.max")
            }
            .disabled(!offersDoneForMorning())
            Button {
                askDoneFor(.day)
            } label: {
                Label("Done for the Day…", systemImage: "moon")
            }
        }
    }

    #if os(macOS)
    /// The Mac's toolbar button: Done for the Morning until the afternoon
    /// starts, then Done for the Day; both are in its menu.
    var doneForToolbarMenu: some View {
        let morning = offersDoneForMorning()
        return Menu {
            doneForMenuItems
        } label: {
            Label(
                morning ? "Done for the Morning" : "Done for the Day",
                systemImage: morning ? "sun.max" : "moon"
            )
        } primaryAction: {
            askDoneFor(morning ? .morning : .day)
        }
        .labelStyle(.titleAndIcon)
        .help(morning
            ? "Move this morning's lessons and meetings to this afternoon"
            : "Move today's lessons and meetings to the next school day")
    }
    #endif

    // MARK: - Asking

    /// Opens the sheet, or says why there's nothing to do.
    func askDoneFor(_ kind: TodayDoneFor.Kind) {
        guard showsDoneFor else {
            toast(kind == .morning
                ? "Done for the Morning works on today's Today, on a school day."
                : "Done for the Day works on today's Today, on a school day.")
            return
        }
        if kind == .morning, !offersDoneForMorning() {
            toast("The morning is already over. Done for the Day moves everything to the next school day.")
            return
        }
        guard let proposal = doneForProposal(kind), !(proposal.lessons.isEmpty && proposal.meetings.isEmpty) else {
            toast(kind == .morning ? "Nothing left to move this morning" : "Nothing left to move today")
            return
        }
        doneForProposal = proposal
    }

    private func doneForProposal(_ kind: TodayDoneFor.Kind, now: Date = Date()) -> TodayDoneFor.Proposal? {
        guard let nextDay = bumpTargetDay() else { return nil }
        let ledger = doneForLedger
        let moving = TodayDoneFor.moving(
            kind, halves: viewModel.halves, started: Set(ledger.started.keys.map { $0.uppercased() })
        )
        var proposal = TodayDoneFor.Proposal(
            kind: kind, today: AppCalendar.startOfDay(now), nextDay: nextDay, nextDayName: bumpTargetName,
            lessons: moving.lessons, meetings: moving.meetings
        )
        let list = viewModel.upNext.lastRunningList
        proposal.currentOrder = list.rows.map(\.token)
        for plan in moving.lessons {
            proposal.lessonLines[plan.objectID] = doneForLine(plan)
            let id = plan.id?.uuidString.uppercased()
            if let row = list.rows.first(where: { $0.planID?.uppercased() == id && id != nil }) {
                proposal.tokens[plan.objectID] = row.token
            }
        }
        for meeting in moving.meetings {
            proposal.meetingLines[meeting.objectID] = "Meeting with \(meetingStudentName(for: meeting))"
        }
        switch kind {
        case .morning: checkAfternoon(&proposal, ledger: ledger, now: now)
        case .day: checkNextMorning(&proposal)
        }
        return proposal
    }

    /// "Stamp Game · Maya S, Theo R".
    private func doneForLine(_ plan: CDLessonAssignment) -> String {
        let name = lessonForPresentation(plan)?.name ?? "A lesson"
        let children = plan.resolvedStudentIDs.map { displayNameForID($0) }
        return children.isEmpty ? name : "\(name) · \(children.joined(separator: ", "))"
    }

    private func slot(_ plan: CDLessonAssignment, ledger: UpNextLedger, keepsTime: Bool) -> TodayDoneFor.Slot {
        TodayDoneFor.Slot(
            id: plan.objectID.uriRepresentation().absoluteString,
            children: Set(plan.resolvedStudentIDs.map { $0.uuidString.uppercased() }),
            length: ledger.length(ofLesson: plan.resolvedLessonID.uuidString),
            setMinute: keepsTime ? plan.setTimeMinute() : nil
        )
    }

    private func group(_ plan: CDLessonAssignment) -> TodayDoneFor.Group {
        TodayDoneFor.Group(
            id: plan.objectID.uriRepresentation().absoluteString,
            lessonName: lessonForPresentation(plan)?.name ?? "a lesson",
            children: Set(plan.resolvedStudentIDs.map { $0.uuidString.uppercased() })
        )
    }

    private func doneForNames(_ plans: [CDLessonAssignment]) -> [String: String] {
        var names: [String: String] = [:]
        for id in plans.flatMap(\.resolvedStudentIDs) { names[id.uuidString.uppercased()] = displayNameForID(id) }
        return names
    }

    /// Room this afternoon (what doesn't fit goes to the next school day)
    /// and children with two lessons there.
    private func checkAfternoon(_ proposal: inout TodayDoneFor.Proposal, ledger: UpNextLedger, now: Date) {
        let afternoon = viewModel.halves.afternoon.compactMap { item -> CDLessonAssignment? in
            if case .lesson(let plan) = item, !plan.isPresented { return plan }
            return nil
        }
        if let day = doneForTimingDay(now: now) {
            let noRoom = TodayDoneFor.noRoom(
                moving: proposal.lessons.map { slot($0, ledger: ledger, keepsTime: false) },
                staying: afternoon.map { slot($0, ledger: ledger, keepsTime: true) },
                day: day, nowMinute: MeetingTime.nowMinute(on: now, now: now) ?? 0
            )
            proposal.noRoom = Set(proposal.lessons.filter {
                noRoom.contains($0.objectID.uriRepresentation().absoluteString)
            }.map(\.objectID))
            guard day.onePerHalf else { return }
            let givenThisAfternoon = viewModel.todaysLessons.filter { plan in
                guard plan.isPresented, let at = plan.presentedAt else { return false }
                return DayPeriod(scheduledFor: at) == .afternoon
            }
            let doubles = TodayDoneFor.doubles(
                moving: proposal.movingToAfternoon.map(group),
                others: (afternoon + givenThisAfternoon).map(group),
                names: doneForNames(proposal.lessons + afternoon + givenThisAfternoon),
                allowed: day.mayDoubleUp[.afternoon] ?? [], when: "this afternoon"
            )
            proposal.doubleLines = doubles.lines
            proposal.pinning = Set(proposal.movingToAfternoon.filter {
                doubles.ids.contains($0.objectID.uriRepresentation().absoluteString)
            }.map(\.objectID))
        }
    }

    /// Children who'd have two lessons the next school day's morning: Up
    /// next gives the second in the afternoon, and the sheet says so.
    private func checkNextMorning(_ proposal: inout TodayDoneFor.Proposal) {
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(format: "scheduledForDay == %@", proposal.nextDay as NSDate)
        let planned = viewContext.safeFetch(request).filter { plan in
            guard !plan.isPresented, let at = plan.scheduledFor else { return false }
            return DayPeriod(scheduledFor: at) == .morning
        }
        let moved = Set(proposal.lessons.map(\.objectID))
        let others = planned.filter { !moved.contains($0.objectID) }
        proposal.doubleLines = TodayDoneFor.doubles(
            moving: proposal.lessons.map(group), others: others.map(group),
            names: doneForNames(proposal.lessons + others), when: "\(proposal.nextDayName) morning"
        ).lines
    }

    // MARK: - Moving

    func moveDoneFor(_ proposal: TodayDoneFor.Proposal, thenWrapUp: Bool) {
        let ledger = viewModel.upNext.ledger
        do {
            let receipt = try TodayDoneFor.apply(
                proposal, ledger: ledger, context: viewContext, saveCoordinator: saveCoordinator
            )
            viewModel.reload()
            dependencies.toastService.show(
                proposal.doneLine, type: .success, duration: 8,
                undoAction: { undoDoneFor(receipt) }
            )
            if thenWrapUp { openWrapUp() }
        } catch {
            dependencies.toastService.showError(
                TodayDoneFor.MoveError.saveFailed.errorDescription ?? "Couldn't move today's lessons. Try again."
            )
        }
    }

    private func undoDoneFor(_ receipt: TodayDoneFor.Receipt) {
        do {
            try TodayDoneFor.undo(
                receipt, ledger: viewModel.upNext.ledger, context: viewContext, saveCoordinator: saveCoordinator
            )
            viewModel.reload()
        } catch {
            dependencies.toastService.showError(
                TodayDoneFor.MoveError.undoSaveFailed.errorDescription ?? "Couldn't undo. Try again."
            )
        }
    }
}

// MARK: - The sheet

/// "Move 4 lessons and 1 meeting to this afternoon?", what moves, what has
/// no room, and any child who'd have two lessons in one half.
struct TodayDoneForSheet: View {
    let proposal: TodayDoneFor.Proposal
    /// Move and Wrap Up, for Done for the Day on Today; Up next's Calendar has no Wrap Up.
    var offersWrapUp = true
    let onMove: (_ thenWrapUp: Bool) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(
                        proposal.kind == .morning ? proposal.movingToAfternoon : proposal.lessons, id: \.objectID
                    ) { plan in
                        Text(proposal.lessonLines[plan.objectID] ?? "A lesson")
                    }
                    ForEach(proposal.meetings, id: \.objectID) { meeting in
                        Text(proposal.meetingLines[meeting.objectID] ?? "A meeting")
                    }
                } header: {
                    Text(proposal.question)
                        .font(.headline)
                        .textCase(nil)
                }
                if proposal.kind == .morning, !proposal.movingToNextDay.isEmpty {
                    Section {
                        ForEach(proposal.movingToNextDay, id: \.objectID) { plan in
                            Text(proposal.lessonLines[plan.objectID] ?? "A lesson")
                        }
                    } header: {
                        Text("No room this afternoon")
                    } footer: {
                        Text("These go first on \(proposal.nextDayName) morning instead.")
                    }
                }
                if !proposal.doubleLines.isEmpty {
                    Section {
                        ForEach(proposal.doubleLines, id: \.self) { line in
                            Label(line, systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                        }
                    } header: {
                        Text("Two lessons in one half")
                    } footer: {
                        Text(proposal.kind == .morning
                            ? "Moving them anyway keeps both this afternoon."
                            : "Up next gives the second one in the afternoon.")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(proposal.kind == .morning ? "Done for the Morning" : "Done for the Day")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(proposal.doubleLines.isEmpty || proposal.kind == .day ? "Move" : "Move Anyway") {
                        dismiss()
                        onMove(false)
                    }
                }
                if proposal.kind == .day, offersWrapUp {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Move and Wrap Up") {
                            dismiss()
                            onMove(true)
                        }
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, idealWidth: 420, minHeight: 300)
        #endif
    }
}
