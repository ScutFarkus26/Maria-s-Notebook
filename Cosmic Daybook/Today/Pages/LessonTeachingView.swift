// LessonTeachingView.swift
// The teaching view (plan "Lesson pages beside Today", B): one lesson's pages
// filling the screen, with what the guide needs while she gives it. A
// full-screen cover on iPhone and iPad, a large sheet on the Mac (it reads
// Today's own state, so it stays with Today rather than in a window of its
// own).
//
// Top: ‹ Today, the lesson, its place in the day, the page, Other files and
// Print. Bottom: the children, Given (the same Given sheet as Today's rows,
// shown from here since Today's own sheet can't show over this one), and
// Next lesson, the next one in Today's order not recorded yet.

import CoreData
import SwiftUI

struct LessonTeachingView: View {
    /// Nil when the lesson has left today (bumped, or deleted).
    let item: LessonPagesItem?
    /// The lesson Next lesson moves to; nil when none is left.
    let next: LessonPagesItem?
    let upNext: UpNextTodayModel
    /// The Given sheet's model for the lesson showing (`TodayView.givenModel`).
    let makeGiven: (UUID) -> UpNextGiven?
    /// After the Given sheet closes: Today reloads, and says what was saved.
    let onGivenClosed: (String?) -> Void
    /// Start's moves: the whole lesson to the next school day (nil), or these
    /// children onto it there while the rest stay.
    let onMove: (UUID, Set<UUID>?) -> Void
    let onNext: (UUID) -> Void
    let onClose: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator

    @State private var file = LessonPagesFile()
    @State private var given: UpNextGiven?
    /// The album page showing in place of pages, for a lesson with none.
    @State private var albumPage: AlbumPanelPage?
    /// What was saved, shown on the bar for a moment (Today's toast is under this view).
    @State private var savedLine: String?
    /// When this lesson was started (Up next running list), nil before Start.
    @State private var startedAt: Date?
    @State private var starting: UpNextGiven?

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
                    if let item { onMove(item.id, nil) }
                },
                onCancel: { starting = nil },
                readyChecks: upNext.readyChecks(for: given)
            )
        }
        .sheet(item: $given) { given in
            GivenSheet(model: upNext, given: given) { line in
                self.given = nil
                onGivenClosed(line)
                if let line { show(line) }
            }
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

    @ViewBuilder
    private var actions: some View {
        if let item {
            if item.isRecorded {
                Label("Given", systemImage: "checkmark.circle.fill")
                    .font(AppTheme.ScaledFont.bodySemibold)
                    .foregroundStyle(.green)
            } else {
                startControls(item)
                Button {
                    given = makeGiven(item.id)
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
        if let next {
            Button {
                onNext(next.id)
            } label: {
                HStack(spacing: 4) {
                    Text("Next lesson: \(next.lessonName)")
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                }
                .frame(minHeight: 32)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .help("Shows the next lesson not yet given today")
        }
    }

    // MARK: - Start

    /// Start before the lesson; "Started 9:22" and Undo Start once begun.
    @ViewBuilder
    private func startControls(_ item: LessonPagesItem) -> some View {
        if let startedAt {
            Text("Started \(startedAt.formatted(date: .omitted, time: .shortened))")
                .font(AppTheme.ScaledFont.callout)
                .foregroundStyle(.secondary)
            Button("Undo Start") { setStarted(nil) }
                .buttonStyle(.borderless)
                .help("Takes the start back; the times after it go back too")
        } else {
            Button {
                starting = makeGiven(item.id)
            } label: {
                Text("Start").frame(minHeight: 32)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .help("Checks who is here and earlier work, then starts the lesson")
        }
    }

    private var ledger: UpNextLedger { upNext.ledger.withRecords(in: viewContext) }

    private func loadStarted() {
        startedAt = item.flatMap { ledger.started[$0.id.uuidString.uppercased()] }
    }

    private func setStarted(_ date: Date?) {
        guard let item else { return }
        ledger.setStarted(date, planID: item.id.uuidString)
        saveCoordinator.save(viewContext, reason: date == nil ? "Undo Start" : "Start a lesson")
        loadStarted()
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
        guard let item else { return }
        switch outcome {
        case .moveGroup:
            onMove(item.id, nil)
        case .start(let without):
            if !without.isEmpty { onMove(item.id, without) }
            setStarted(Date())
            show("Started")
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
