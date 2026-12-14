//
//  TodayWrapUpSections.swift
//  Cosmic Daybook
//
//  Today in Wrap-up (plan "Today in two halves", step 6, `TodayWrapUp`):
//  the end-of-day sweep on the page instead of in a sheet.
//
//  1. Answer what wasn't recorded: earlier days' plans nobody answered,
//     oldest first.
//  2. Today's lessons still open.
//  3. Ready for the next school day (`ReadyForTomorrowSections`, plan
//     "Ready for tomorrow"): the day, a run-through and who is getting
//     ready, with a Print… menu.
//  4. Still need these? (`UpNextStillNeedTheseSection`, plan "Up next in
//     three layers"): special cases that stay, every few weeks; hidden
//     when none is due.
//
//  Finish records a lesson for everyone there in one tap; with someone absent
//  or `LessonSweep.Row.asksFirst` it opens "How did it go?" on that day.
//  Lessons given today with no work offer Add work…. Not given is the sweep's
//  "Back to Next up": the plan stays, undated, waiting with its children
//  (`LessonSweep.backToNextUp`). The last answer can be undone.
//
//  "Before you leave" (a note, the todos) is drawn by Today itself, which owns
//  those sheets. The sweep sheet stays for its other way in (the 3:45 chat's
//  link).
//

import CoreData
import SwiftUI

struct TodayWrapUpSections: View {
    let today: Date
    /// Bumped by Today's reload, so an answer given elsewhere shows here.
    let reloadToken: Int
    let name: (UUID) -> String
    /// Today's Up next model, whose running list gives the next day's times.
    var upNext: UpNextTodayModel?
    /// Given… when someone was absent: the Given sheet, on the plan's day.
    let onGivenSheet: (CDLessonAssignment, Date) -> Void
    /// After any answer or undo: Today reloads, and gives back its new
    /// `reloadToken` (so the page, which reads straight after, doesn't read
    /// again when that token arrives).
    let onChange: () -> Int

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dependencies) private var dependencies
    @State private var earlier: [LessonSweep.Row] = []
    @State private var todays: [LessonSweep.Row] = []
    @State private var givenToday: [LessonSweep.Row] = []
    @State private var ready: ReadyForTomorrow?
    /// Special cases "Still need these?" asks about (`UpNextStillNeedTheseSection`).
    @State private var stillNeed: [UpNextException] = []
    @State private var last: LastAnswer?
    @State private var failure: String?
    @State private var showsAllEarlier = false
    /// Today's token the page has already read for, after an answer here.
    @State private var readFor: Int?

    /// How many earlier rows show before Show All.
    private static let shownFirst = 4

    /// The answer the Undo button takes back.
    private enum LastAnswer {
        case given(line: String, undo: LessonRecorder.Undo)
        case notGiven(line: String, objectID: NSManagedObjectID, scheduledFor: Date)

        var line: String {
            switch self {
            case .given(let line, _), .notGiven(let line, _, _): line
            }
        }
    }

    var body: some View {
        Group {
            if last != nil || failure != nil { statusSection }
            answerSection(
                title: "Answer what wasn't recorded", rows: earlier,
                trailing: earlier.isEmpty ? nil : earlierTrailing, showsAll: showsAllEarlier
            )
            answerSection(
                title: "Today's lessons still open", rows: todays,
                trailing: todays.isEmpty ? nil : "\(todays.count) open", showsAll: true
            )
            TodayGivenWithoutWorkSection(rows: givenToday, onAddWork: addWork)
            if ready != nil, earlier.isEmpty, todays.isEmpty { allAnsweredSection }
            // The ready section always draws, so it carries the loading:
            // on the Group, `onAppear` would wait for a child that only
            // shows once something has loaded.
            ReadyForTomorrowSections(
                ready: ready, reloadToken: reloadToken, onLoad: tokenMoved, onSaved: reload, onChange: answered
            )
            UpNextStillNeedTheseSection(due: stillNeed, today: today, onChange: reload)
        }
    }

    // MARK: - Status

    private var statusSection: some View {
        Section {
            if let last {
                HStack(spacing: 10) {
                    Text(last.line)
                        .font(AppTheme.ScaledFont.callout)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("Undo") { undo(last) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityLabel("Undo: \(last.line)")
                }
            }
            if let failure {
                Text(failure)
                    .font(AppTheme.ScaledFont.callout)
                    .foregroundStyle(.red)
            }
        }
    }

    // MARK: - 1 and 2: answers

    private var earlierTrailing: String {
        guard let oldest = earlier.first?.day else { return "" }
        return "\(earlier.count) from \(oldest.formatted(.dateTime.weekday(.abbreviated))) on"
    }

    @ViewBuilder
    private func answerSection(title: String, rows: [LessonSweep.Row], trailing: String?, showsAll: Bool) -> some View {
        if !rows.isEmpty {
            let shown = showsAll ? rows : Array(rows.prefix(Self.shownFirst))
            Section {
                ForEach(shown) { row in
                    answerRow(row)
                        .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
                }
                if shown.count < rows.count {
                    Button("Show All \(rows.count)") { showsAllEarlier = true }
                        .buttonStyle(.borderless)
                        .font(AppTheme.ScaledFont.caption)
                        .frame(minHeight: 44)
                }
            } header: {
                header(title, trailing: trailing)
            }
        }
    }

    private func answerRow(_ row: LessonSweep.Row) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 10) {
                label(row)
                Spacer(minLength: 8)
                buttons(row)
            }
            VStack(alignment: .leading, spacing: 8) {
                label(row)
                buttons(row)
            }
        }
    }

    private func label(_ row: LessonSweep.Row) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(row.lessonName).font(AppTheme.ScaledFont.calloutSemibold)
            Text(subtitle(row))
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .accessibilityElement(children: .combine)
    }

    /// "Wed · Noa, Eli · all here"; today's rows leave the day out.
    private func subtitle(_ row: LessonSweep.Row) -> String {
        let isToday = AppCalendar.shared.isDate(row.day, inSameDayAs: today)
        let day = isToday ? [] : [row.day.formatted(.dateTime.weekday(.abbreviated))]
        return (day + [row.childNames, row.attendanceLine]).joined(separator: " · ")
    }

    private func buttons(_ row: LessonSweep.Row) -> some View {
        HStack(spacing: 8) {
            Button("Not given") { notGiven(row) }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .accessibilityLabel("\(row.lessonName) wasn't given")
                .accessibilityHint("Goes back to Next up, with no date")
            Button(row.givesInOneTap ? "Finish" : "Finish…") { given(row) }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 44)
                .accessibilityLabel(row.givesInOneTap
                    ? "\(row.lessonName) was given, and everyone took part"
                    : "\(row.lessonName) was given: choose who took part")
        }
        .controlSize(.small)
        .fixedSize()
    }

    // MARK: - Given today, no work

    /// Opens "How did it go?" on a lesson already given, to set its work.
    private func addWork(_ row: LessonSweep.Row) {
        guard let plan = viewContext.existing(CDLessonAssignment.self, row.objectID), !plan.isDeleted else {
            reload()
            return
        }
        onGivenSheet(plan, row.day)
    }

    // MARK: - Loading

    private func reload() {
        let start = AppCalendar.startOfDay(today)
        let days = LessonSweep.days(today: today, name: name, context: viewContext)
        // `days` is latest first; the page answers the oldest first.
        earlier = days.filter { $0.day < start }.reversed().flatMap(\.rows)
        todays = days.filter { $0.day >= start }.flatMap(\.rows)
        givenToday = LessonSweep.givenWithoutWork(today: today, name: name, context: viewContext)
        let list = upNext.flatMap { $0.isActive ? UpNextRunningListBuilder.build(from: $0, context: viewContext) : nil }
        ready = ReadyForTomorrow.load(today: today, runningList: list, context: viewContext)
        stillNeed = UpNextStillNeedTheseSection.due(today: today, context: viewContext)
    }

    // MARK: - Answers

    private func given(_ row: LessonSweep.Row) {
        failure = nil
        guard let plan = viewContext.existing(CDLessonAssignment.self, row.objectID), !plan.isDeleted,
              !plan.isGiven else {
            failure = LessonSweep.SweepError.gone.errorDescription
            reload()
            return
        }
        guard row.givesInOneTap else {
            onGivenSheet(plan, row.day)
            return
        }
        do {
            let result = try LessonRecorder.give(
                plan, on: row.day, choices: LessonRecorder.Choices(),
                context: viewContext, saveCoordinator: dependencies.saveCoordinator
            )
            last = .given(line: LessonSweep.givenLine(row, receipt: result.receipt), undo: result.undo)
        } catch {
            failure = (error as? LocalizedError)?.errorDescription ?? "Couldn't record the lesson. Try again."
        }
        answered()
    }

    private func notGiven(_ row: LessonSweep.Row) {
        failure = nil
        let scheduled = viewContext.existing(CDLessonAssignment.self, row.objectID)?.scheduledFor
        do {
            try LessonSweep.backToNextUp(row, context: viewContext, saveCoordinator: dependencies.saveCoordinator)
            if let scheduled {
                last = .notGiven(line: LessonSweep.backLine(row), objectID: row.objectID, scheduledFor: scheduled)
            }
        } catch {
            failure = (error as? LocalizedError)?.errorDescription ?? "Couldn't save the change. Try again."
        }
        answered()
    }

    private func undo(_ answer: LastAnswer) {
        failure = nil
        do {
            switch answer {
            case .given(_, let undo):
                try LessonRecorder.undo(undo, context: viewContext, saveCoordinator: dependencies.saveCoordinator)
            case .notGiven(_, let objectID, let scheduledFor):
                try Self.putBack(
                    objectID, on: scheduledFor, context: viewContext, saveCoordinator: dependencies.saveCoordinator
                )
            }
            last = nil
        } catch {
            failure = "Couldn't undo that. Try again."
        }
        answered()
    }

    /// Today reloads first, so the page reads its fresh Up next list, then
    /// the page reads once.
    private func answered() {
        readFor = onChange()
        reload()
    }

    /// The token moved (or the page appeared): reads, unless an answer here
    /// already read for this very token.
    private func tokenMoved() {
        if let readFor, readFor == reloadToken {
            self.readFor = nil
            return
        }
        readFor = nil
        reload()
    }
}

// MARK: - Reading and putting back

extension TodayWrapUpSections {

    /// Takes back Not given: the plan goes back on the day and place it had.
    static func putBack(
        _ objectID: NSManagedObjectID, on scheduledFor: Date,
        context: NSManagedObjectContext, saveCoordinator: SaveCoordinator
    ) throws {
        guard let plan = context.existing(CDLessonAssignment.self, objectID), !plan.isDeleted, !plan.isGiven else {
            throw LessonSweep.SweepError.gone
        }
        let transaction = ContextMutationTransaction(context: context)
        plan.schedule(for: scheduledFor, using: AppCalendar.shared)
        guard saveCoordinator.save(context, reason: "Undoing Not given", alertOnFailure: false) else {
            transaction.rollback()
            throw LessonSweep.SweepError.saveFailed
        }
        transaction.commit()
        PresentationDetailUtilities.notifyInboxRefresh()
    }
}

// MARK: - Headers and the all-answered line

extension TodayWrapUpSections {
    private var allAnsweredSection: some View {
        Section {
            Label("Every lesson is answered.", systemImage: "checkmark.circle")
                .font(AppTheme.ScaledFont.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func header(_ title: String, trailing: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            sectionTitle(title)
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing)
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.secondary)
                    .textCase(nil)
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        ReadyHeading(title: title)
    }
}
