// UpNextLessonSheet.swift
// The lesson page: a lesson opened from Up next's List, Calendar or
// Children, from Today's rows or from a child's page (Danny, 2026-12-11: "I
// should be able to click on the lesson and get the details"). The lesson's
// own page (`LessonDetailView`), and for a lesson on the calendar a bar along
// the bottom: when the list puts it and who it's for, then one button, Start
// before the lesson and Finish once it's started, and one Later menu for
// everything else (Danny, 2026-12-16: "too many buttons"), through the one
// lesson flow (`LessonFlowHost`). A lesson not given yet opens on its ready
// check (`LessonReadyCheckSection`), where children can be added and taken
// off (`LessonFlowRoster`), with the lesson's own page a tap away.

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

    @State private var flow: LessonFlowRequest?
    @State private var readyCheck: LessonReadyCheck?
    @State private var showsReady = true
    @State private var startedAt: Date?
    /// What was just saved, shown on the bar for a moment.
    @State private var savedLine: String?
    @State private var addsChildren = false

    var body: some View {
        NavigationStack {
            page
                .safeAreaInset(edge: .bottom) {
                    if let plan { bar(plan) }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", action: onClose)
                    }
                }
        }
        .sheet(isPresented: $addsChildren) {
            if let plan {
                LessonFlowChildPicker(plan: plan) { changed(nil) }
            }
        }
        .task {
            loadStarted()
            loadReadyCheck()
        }
        .lessonFlow($flow, model: model, makeGiven: makeGiven) { line in
            loadStarted()
            loadReadyCheck()
            onChange()
            if let line { show(line) }
        }
        #if os(macOS)
        .frame(minWidth: 760, idealWidth: 960, minHeight: 600, idealHeight: 820)
        #endif
    }

    // MARK: - The lesson

    @ViewBuilder
    private var page: some View {
        if let lesson = dependencies.lessonCatalog.lesson(id: opened.lessonID) {
            Group {
                if let readyCheck, let plan, !plan.isPresented {
                    VStack(spacing: 0) {
                        Picker("Show", selection: $showsReady) {
                            Text("Are they ready?").tag(true)
                            Text("The lesson").tag(false)
                        }
                        // A switch between views: segmented on the Mac, tabs elsewhere
                        // (`ScreenViewPicker`).
                        #if os(macOS)
                        .pickerStyle(.segmented)
                        #else
                        .pickerStyle(.tabs)
                        #endif
                        .labelsHidden()
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        if showsReady {
                            ScrollView { readySection(readyCheck, plan: plan).padding(16) }
                        } else {
                            LessonDetailView(lesson: lesson, onDone: onClose)
                        }
                    }
                } else {
                    LessonDetailView(lesson: lesson, onDone: onClose)
                }
            }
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
                if let startedAt {
                    Text(LessonFlowStarts.line(startedAt)).font(AppTheme.ScaledFont.bodySemibold)
                } else if let when = opened.when {
                    Text(when).font(AppTheme.ScaledFont.bodySemibold).monospacedDigit()
                }
                Text(plan.map { $0.resolvedStudentIDs.map(name).joined(separator: ", ") } ?? opened.childNames)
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
            LessonFlowLaterMenu(
                without: giveWithout.map(\.name),
                isStarted: startedAt != nil,
                onLater: { later($0, plan: plan) },
                onGiveWithout: { giveWithout(plan) },
                onFinishNow: { flow = .finish(plan.objectID) },
                onUndoStart: { undoStart(plan) }
            )
            if startedAt == nil {
                Button { flow = .start(plan.objectID) } label: {
                    Label("Start", systemImage: "play.fill")
                        .font(AppTheme.ScaledFont.bodySemibold)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(minHeight: 44)
                .keyboardShortcut(.return, modifiers: .command)
                .help("Starts the lesson; Finish then asks how it went")
            } else {
                LessonFlowFinishButton(isProminent: true) { flow = .finish(plan.objectID) }
            }
        }
    }

    /// The children who aren't ready, when some of the group are.
    private var giveWithout: [ReadyCheckChild] {
        guard let readyCheck else { return [] }
        let notYet = readyCheck.notYet
        return notYet.count < readyCheck.children.count ? notYet : []
    }

    // MARK: - Ready check

    private func readySection(_ check: LessonReadyCheck, plan: CDLessonAssignment) -> some View {
        LessonReadyCheckSection(
            check: check,
            onRemove: { child in
                guard let id = UUID(uuidString: child.id),
                      LessonFlowRoster.remove(id, from: plan, context: viewContext),
                      saveCoordinator.save(viewContext, reason: "Take a child off a lesson") else { return }
                changed("\(child.name) is off this lesson. She stays in Up next for it.")
            },
            onAddChildren: { addsChildren = true }
        )
    }

    // MARK: - Later, without, adding children

    private func later(_ later: LessonFlowLater, plan: CDLessonAssignment) {
        later.apply(to: plan, context: viewContext)
        guard saveCoordinator.save(viewContext, reason: "Move a lesson later") else { return }
        changed(later.line(from: Date(), context: viewContext))
    }

    private func giveWithout(_ plan: CDLessonAssignment) {
        let ids = Set(giveWithout.compactMap { UUID(uuidString: $0.id) })
        LessonFlowLater.takeOff(ids, from: plan, context: viewContext)
        guard saveCoordinator.save(viewContext, reason: "Give a lesson without a child") else { return }
        changed(nil)
        flow = .start(plan.objectID)
    }

    private func undoStart(_ plan: CDLessonAssignment) {
        LessonFlowStarts.set(
            nil, plan: plan, ledger: model.ledger, context: viewContext, saveCoordinator: saveCoordinator
        )
        loadStarted()
        onChange()
    }

    /// Saved: the ready check and the page behind it catch up.
    private func changed(_ line: String?) {
        loadReadyCheck()
        onChange()
        if let line { show(line) }
    }

    /// Her short name: from the list, else the class.
    private func name(_ id: UUID) -> String {
        names[id.uuidString.uppercased()]
            ?? dependencies.roster.enrolled.first { $0.id == id }?.shortName ?? "A child"
    }

    private func loadReadyCheck() {
        guard let plan, !plan.isPresented, let lesson = plan.lesson else {
            readyCheck = nil
            return
        }
        readyCheck = LessonReadyCheck.load(
            lesson: lesson, childIDs: plan.resolvedStudentIDs,
            names: name,
            lessons: dependencies.lessonCatalog.all, context: viewContext
        )
    }

    // MARK: - Start and Finish

    /// The sheet's lesson, with each child's earlier work to check, as Today builds it.
    private func makeGiven(_ plan: CDLessonAssignment) -> UpNextGiven {
        let lines = plan.id.flatMap {
            TodayViewModel.checkFirstLines(
                for: [plan], lessons: dependencies.lessonCatalog.all, in: viewContext
            )[$0]
        } ?? [:]
        return model.given(
            for: plan, name: name,
            checkFirst: lines.mapValues(\.line), earlierPractice: lines.mapValues(\.practice),
            context: viewContext
        )
    }

    private func loadStarted() {
        startedAt = plan.flatMap { LessonFlowStarts.started($0, ledger: model.ledger.withRecords(in: viewContext)) }
    }

    private func show(_ line: String) {
        savedLine = line
        Task {
            try? await Task.sleep(for: .seconds(3))
            if savedLine == line { savedLine = nil }
        }
    }
}
