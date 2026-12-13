// LessonTeachingView.swift
// The teaching view (plan "Lesson pages beside Today", B): one lesson's pages
// filling the screen, with what the guide needs while she gives it. A
// full-screen cover on iPhone and iPad, a large sheet on the Mac (it reads
// Today's own state, so it stays with Today rather than in a window of its
// own).
//
// Top: ‹ Today, the lesson, its place in the day, the page, Other files and
// Print. Bottom: the children, then the lesson's three steps in order, Start
// › Finish › Next lesson, with only the current one prominent (plan "Giving
// a lesson", step 8). Start and Finish are the one lesson flow
// (`LessonFlowHost`), shown from here since Today's own sheets can't show
// over this view; Next lesson is the next one in Today's order not recorded.

import CoreData
import SwiftUI

struct LessonTeachingView: View {
    /// Nil when the lesson has left today (bumped, or deleted).
    let item: LessonPagesItem?
    /// The lesson Next lesson moves to; nil when none is left.
    let next: LessonPagesItem?
    let upNext: UpNextTodayModel
    /// The How did it go? sheet's lesson for a plan (`TodayView.givenModel`).
    let makeGiven: (CDLessonAssignment) -> UpNextGiven
    /// After anything the flow saved: Today reloads, and says what was saved.
    let onGivenClosed: (String?) -> Void
    let onNext: (UUID) -> Void
    let onClose: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator

    @State private var file = LessonPagesFile()
    @State private var flow: LessonFlowRequest?
    /// The album page showing in place of pages, for a lesson with none.
    @State private var albumPage: AlbumPanelPage?
    /// What was saved, shown on the bar for a moment (Today's toast is under this view).
    @State private var savedLine: String?
    /// When this lesson was started (Up next running list), nil before Start.
    @State private var startedAt: Date?

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            middle
            Divider()
            bottomBar
        }
        .background(.background)
        .onChange(of: item?.id) { albumPage = nil }
        .task(id: item?.id) { loadStarted() }
        .lessonFlow($flow, model: upNext, makeGiven: makeGiven) { line in
            loadStarted()
            onGivenClosed(line)
            if let line { show(line) }
        }
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(spacing: 12) {
            Button(action: onClose) {
                Label("Today", systemImage: "chevron.left")
            }
            .keyboardShortcut(.cancelAction)
            .help("Back to Today")
            .frame(minWidth: 120, alignment: .leading)

            VStack(spacing: 2) {
                Text(item?.lessonName ?? "Lesson Pages")
                    .font(AppTheme.ScaledFont.bodySemibold)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(AppTheme.ScaledFont.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)

            HStack(spacing: 8) {
                if let item, albumPage == nil {
                    LessonPagesFileButtons(item: item, file: file)
                }
            }
            .buttonStyle(.bordered)
            .frame(minWidth: 120, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    /// "9:00 AM · Geometry · Lines · 3 of 7 · page 1 of 3".
    private var subtitle: String? {
        let page = albumPage == nil
            ? LessonPagesText.pagePlace(page: file.currentPage + 1, of: file.pageCount)
            : nil
        let parts = [item?.placeLine, page].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: - Middle

    @ViewBuilder
    private var middle: some View {
        if let albumPage {
            AlbumPagePanel(page: albumPage) { self.albumPage = nil }
        } else if let item {
            LessonPagesBody(item: item, file: file) { albumPage = $0 }
        } else {
            ContentUnavailableView(
                "Not on Today",
                systemImage: "calendar.badge.minus",
                description: Text("This lesson isn't on today's list any more.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Bottom bar

    private var bottomBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                children
                Spacer(minLength: 12)
                actions
            }
            VStack(alignment: .leading, spacing: 10) {
                children
                HStack(spacing: 12) { actions }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var children: some View {
        if let savedLine {
            Label(savedLine, systemImage: "checkmark.circle.fill")
                .font(AppTheme.ScaledFont.callout)
                .foregroundStyle(.green)
                .lineLimit(2)
        } else if let item, !item.children.isEmpty {
            TodayStudentChips(chips: item.children)
                .frame(maxWidth: 520, alignment: .leading)
        }
    }

    /// The plan showing, while it's still there.
    private var plan: CDLessonAssignment? {
        guard let item, let plan = viewContext.object(CDLessonAssignment.self, id: item.id), !plan.isDeleted
        else { return nil }
        return plan
    }

    /// Where the lesson is: before Start, started, or given.
    private var step: TeachingStep {
        if item?.isRecorded == true { return .given }
        return startedAt == nil ? .start : .finish
    }

    /// Start › Finish › Next lesson, the current step prominent.
    @ViewBuilder
    private var actions: some View {
        if item != nil {
            HStack(spacing: 8) {
                switch step {
                case .start:
                    stepButton("Start", systemImage: "play.fill", prominent: true) {
                        if let plan { flow = .start(plan.objectID) }
                    }
                case .finish, .given:
                    doneStep(startedAt.map(LessonFlowStarts.line) ?? "Started", undo: step == .finish)
                }
                stepArrow
                if step == .given {
                    doneStep("Finished", undo: false)
                } else {
                    stepButton("Finish", systemImage: "checkmark", prominent: step == .finish) {
                        if let plan { flow = .finish(plan.objectID) }
                    }
                    .keyboardShortcut(.return, modifiers: .command)
                }
                if next != nil { stepArrow }
            }
        }
        if let next {
            stepButton("Next: \(next.lessonName)", systemImage: "chevron.right", prominent: step == .given) {
                onNext(next.id)
            }
            .help("Shows the next lesson not yet given today")
        }
    }

    private enum TeachingStep { case start, finish, given }

    private var stepArrow: some View {
        Image(systemName: "chevron.right")
            .font(AppTheme.ScaledFont.caption)
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }

    /// A step already behind: "✓ Started 9:22" (with Undo while it's the last one).
    private func doneStep(_ title: String, undo: Bool) -> some View {
        HStack(spacing: 6) {
            Label(title, systemImage: "checkmark.circle.fill")
                .font(AppTheme.ScaledFont.callout)
                .foregroundStyle(.green)
                .lineLimit(1)
            if undo {
                Button("Undo") { setStarted(nil) }
                    .buttonStyle(.borderless)
                    .frame(minHeight: 44)
                    .help("Takes the start back; the times after it go back too")
            }
        }
    }

    @ViewBuilder
    private func stepButton(
        _ title: String, systemImage: String, prominent: Bool, action: @escaping () -> Void
    ) -> some View {
        let button = Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(prominent ? AppTheme.ScaledFont.bodySemibold : AppTheme.ScaledFont.callout)
                .lineLimit(1)
                .padding(.horizontal, prominent ? 10 : 2)
                .frame(minHeight: 32)
        }
        .controlSize(prominent ? .large : .regular)
        .frame(minHeight: 44)
        if prominent {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered)
        }
    }

    // MARK: - Start

    private var ledger: UpNextLedger { upNext.ledger.withRecords(in: viewContext) }

    private func loadStarted() {
        startedAt = plan.flatMap { LessonFlowStarts.started($0, ledger: ledger) }
    }

    private func setStarted(_ date: Date?) {
        guard let plan else { return }
        LessonFlowStarts.set(
            date, plan: plan, ledger: upNext.ledger, context: viewContext, saveCoordinator: saveCoordinator
        )
        loadStarted()
    }

    private func show(_ line: String) {
        savedLine = line
        Task {
            try? await Task.sleep(for: .seconds(3))
            if savedLine == line { savedLine = nil }
        }
    }
}
