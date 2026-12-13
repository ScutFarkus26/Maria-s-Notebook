// UpNextLessonSheet.swift
// The lesson page: a lesson opened from Up next's List, Calendar or
// Children, from Today's rows or from a child's page (Danny, 2026-12-11: "I
// should be able to click on the lesson and get the details"). The lesson's
// own page (`LessonDetailView`), and for a lesson on the calendar a bar along
// the bottom: when the list puts it and who it's for, then Start and Finish
// on any day's lesson (plan "Giving a lesson", step 2), through the one
// lesson flow (`LessonFlowHost`).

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
        .lessonFlow($flow, model: model, makeGiven: makeGiven) { line in
            loadStarted()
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
            LessonFlowStartControls(startedAt: startedAt) {
                flow = .start(plan.objectID)
            } onUndo: {
                LessonFlowStarts.set(
                    nil, plan: plan, ledger: model.ledger, context: viewContext, saveCoordinator: saveCoordinator
                )
                loadStarted()
                onChange()
            }
            LessonFlowFinishButton(isProminent: true) { flow = .finish(plan.objectID) }
        }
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
            for: plan, name: { names[$0.uuidString.uppercased()] ?? "A child" },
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
