// UpNextLessonSheet.swift
// A lesson opened from Up next's List, Calendar or Children (Danny,
// 2026-12-11: "I should be able to click on the lesson and get the
// details"). The lesson's own page (`LessonDetailView`: where it sits in its
// strand, its pages and everything folded below), and for a lesson on the
// calendar a bar along the bottom: when the list puts it and who it's for,
// then Start (today's lessons) and Given. Start and Given are Today's own
// sheets (`UpNextStartSheet`, `GivenSheet`); Start's moves are Today's too
// (a whole lesson to the next school day, or the children not here onto it
// through `TodayAbsentMover`).

import CoreData
import SwiftUI

struct UpNextLessonSheet: View {
    let opened: UpNextOpenedLesson
    let model: UpNextTodayModel
    /// child id (upper-cased) → name, from the list.
    let names: [String: String]
    /// After anything is saved: the page rebuilds its list.
    let onChange: () -> Void
    let onClose: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator
    @Environment(\.dependencies) private var dependencies

    @State private var starting: UpNextGiven?
    @State private var given: UpNextGiven?
    @State private var startedAt: Date?
    /// What was just saved, shown on the bar for a moment.
    @State private var savedLine: String?

    var body: some View {
        NavigationStack {
            page
                .safeAreaInset(edge: .bottom) {
                    if let plan { bar(plan) }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done", action: onClose)
                    }
                }
        }
        .task { loadStarted() }
        .sheet(item: $starting) { given in
            UpNextStartSheet(
                given: given,
                onSettle: settle,
                onOutcome: { outcome in
                    starting = nil
                    begin(outcome)
                },
                onNotToday: {
                    starting = nil
                    moveWholeLesson()
                },
                onCancel: { starting = nil },
                readyChecks: model.readyChecks(for: given)
            )
        }
        .sheet(item: $given) { given in
            GivenSheet(model: model, given: given) { line in
                self.given = nil
                onChange()
                if let line { show(line) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 760, idealWidth: 960, minHeight: 600, idealHeight: 820)
        #endif
    }

    // MARK: - The lesson

    @ViewBuilder
    private var page: some View {
        if let lesson = dependencies.lessonCatalog.lesson(id: opened.lessonID) {
            LessonDetailView(lesson: lesson, onDone: onClose)
                .navigationTitle(lesson.name.isEmpty ? "Lesson" : lesson.name)
        } else {
            ContentUnavailableView(
                "Lesson Not Found",
                systemImage: "book.closed",
                description: Text("This lesson isn't in the library any more.")
            )
        }
    }

    /// The plan on the calendar, while it's still there.
    private var plan: CDLessonAssignment? {
        guard let planID = opened.planID,
              let plan = viewContext.object(CDLessonAssignment.self, id: planID), !plan.isDeleted
        else { return nil }
        return plan
    }

    // MARK: - The bar

    private func bar(_ plan: CDLessonAssignment) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                place
                Spacer(minLength: 12)
                actions(plan)
            }
            VStack(alignment: .leading, spacing: 10) {
                place
                HStack(spacing: 12) { actions(plan) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.bar)
    }

    /// "Today ~9:15 · Maya S, Theo R", or what was just saved.
    @ViewBuilder
    private var place: some View {
        if let savedLine {
            Label(savedLine, systemImage: "checkmark.circle.fill")
                .font(AppTheme.ScaledFont.callout)
                .foregroundStyle(.green)
                .lineLimit(2)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                if let when = opened.when {
                    Text(when).font(AppTheme.ScaledFont.bodySemibold).monospacedDigit()
                }
                Text(opened.childNames)
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
    }

    @ViewBuilder
    private func actions(_ plan: CDLessonAssignment) -> some View {
        if plan.isPresented {
            Label("Given", systemImage: "checkmark.circle.fill")
                .font(AppTheme.ScaledFont.bodySemibold)
                .foregroundStyle(.green)
        } else {
            if opened.isToday { startControls(plan) }
            Button {
                given = makeGiven(plan)
            } label: {
                Text("Finish")
                    .font(AppTheme.ScaledFont.bodySemibold)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 32)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.return, modifiers: .command)
            .help("Records this lesson")
        }
    }

    /// Start before the lesson; "Started 9:22" and Undo Start once begun.
    @ViewBuilder
    private func startControls(_ plan: CDLessonAssignment) -> some View {
        if let startedAt {
            Text("Started \(startedAt.formatted(date: .omitted, time: .shortened))")
                .font(AppTheme.ScaledFont.callout)
                .foregroundStyle(.secondary)
            Button("Undo Start") { setStarted(nil) }
                .buttonStyle(.borderless)
                .help("Takes the start back; the times after it go back too")
        } else {
            Button {
                starting = makeGiven(plan)
            } label: {
                Text("Start").frame(minHeight: 32)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .help("Checks who is here and earlier work, then starts the lesson")
        }
    }

    // MARK: - Start and Given

    /// The Given sheet's lesson, with each child's earlier work to check, as
    /// Today builds it.
    private func makeGiven(_ plan: CDLessonAssignment) -> UpNextGiven {
        let lines = plan.id.flatMap {
            TodayViewModel.checkFirstLines(
                for: [plan], lessons: dependencies.lessonCatalog.all, in: viewContext
            )[$0]
        } ?? [:]
        return model.given(
            for: plan, name: { names[$0.uuidString.uppercased()] ?? "A child" },
            checkFirst: lines.mapValues(\.line), earlierPractice: lines.mapValues(\.practice),
            context: viewContext
        )
    }

    private var ledger: UpNextLedger { model.ledger.withRecords(in: viewContext) }

    private func loadStarted() {
        startedAt = opened.planID.flatMap { ledger.started[$0.uuidString.uppercased()] }
    }

    private func setStarted(_ date: Date?) {
        guard let planID = opened.planID else { return }
        ledger.setStarted(date, planID: planID.uuidString)
        saveCoordinator.save(viewContext, reason: date == nil ? "Undo Start" : "Start a lesson")
        loadStarted()
        onChange()
    }

    private func settle(_ answers: [NSManagedObjectID: PracticeAnswer]) -> Bool {
        do {
            try LessonRecorder.settle(answers, context: viewContext, saveCoordinator: saveCoordinator)
            return true
        } catch {
            return false
        }
    }

    private func begin(_ outcome: UpNextStartAnswers.Outcome) {
        switch outcome {
        case .moveGroup:
            moveWholeLesson()
        case .start(let without):
            if !without.isEmpty { moveChildren(without) }
            setStarted(Date())
            show("Started")
        }
    }

    // MARK: - Moving to the next school day

    private var nextSchoolDay: Date {
        SchoolCalendarService.shared.nextSchoolDaySync(
            after: AppCalendar.shared.startOfDay(for: Date()), using: viewContext
        )
    }

    private var nextDayName: String {
        TodayBumpDay.name(for: nextSchoolDay, today: Date(), calendar: AppCalendar.shared)
    }

    /// Not today: the whole lesson to the next school day, as Today's bump.
    private func moveWholeLesson() {
        guard let plan else { return }
        let name = nextDayName
        plan.schedule(onDay: nextSchoolDay, keepingTimeUsing: AppCalendar.shared)
        guard saveCoordinator.save(viewContext, reason: "Bump lesson to tomorrow") else { return }
        onChange()
        dependencies.toastService.showSuccess("Moved to \(name)")
        onClose()
    }

    /// The children not here onto the lesson on the next school day; the rest stay.
    private func moveChildren(_ children: Set<UUID>) {
        guard let plan else { return }
        let name = nextDayName
        do {
            guard let receipt = try TodayAbsentMover.moveAbsent(
                from: [plan], absent: children, to: nextSchoolDay,
                context: viewContext, saveCoordinator: saveCoordinator
            ) else { return }
            onChange()
            let moved = receipt.movedStudentIDs.map { names[$0.uuidString.uppercased()] ?? "A child" }.sorted()
            dependencies.toastService.show(
                "Moved \(PresentationSessionSummary.list(moved)) to \(name)",
                type: .success, duration: 6,
                undoAction: { undoMove(receipt) }
            )
        } catch {
            dependencies.toastService.showError(PresentationFailureMessage.message(
                for: error, fallback: TodayAbsentMover.MoveError.saveFailed.errorDescription ?? ""
            ))
        }
    }

    private func undoMove(_ receipt: TodayAbsentMover.Receipt) {
        do {
            try TodayAbsentMover.undo(receipt, context: viewContext, saveCoordinator: saveCoordinator)
            onChange()
        } catch {
            dependencies.toastService.showError(PresentationFailureMessage.message(
                for: error, fallback: TodayAbsentMover.MoveError.undoSaveFailed.errorDescription ?? ""
            ))
        }
    }

    private func show(_ line: String) {
        savedLine = line
        Task {
            try? await Task.sleep(for: .seconds(3))
            if savedLine == line { savedLine = nil }
        }
    }
}
