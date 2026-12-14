// SchoolYearRolloverView.swift
// Guided school-year rollover sheet: assign per-student outcomes, review the
// summary, apply atomically, then offer PDF summaries for departing students.

import SwiftUI
import CoreData

struct SchoolYearRolloverView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dependencies) private var dependencies
    @Environment(\.dismiss) private var dismiss

    /// Enrolled students from the workspace's live roster.
    private var enrolledStudents: [CDStudent] { dependencies.roster.enrolled }

    @State private var viewModel = SchoolYearRolloverViewModel()
    /// Asking before a rollover dated inside the year still under way (#35).
    @State private var confirmingYearInProgress = false

    private var store: SchoolYearStore { dependencies.schoolYearStore }

    var body: some View {
        NavigationStack {
            Group {
                switch viewModel.phase {
                case .assign: assignPhase
                case .review: reviewPhase
                case .done: donePhase
                }
            }
            .navigationTitle(title)
            .inlineNavigationTitle()
            .toolbar { toolbarContent }
        }
        .onAppear {
            viewModel.load(
                students: enrolledStudents.visibleRoster(),
                store: store
            )
        }
        .alert(
            "Rollover Not Applied",
            item: $viewModel.applyErrorMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { message in
            Text(message)
        }
        .confirmationDialog(
            "Close Out \(viewModel.outgoingYear(store: store).label)?",
            isPresented: $confirmingYearInProgress,
            titleVisibility: .visible
        ) {
            Button("Apply Rollover") {
                viewModel.apply(context: viewContext, store: store)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(viewModel.yearInProgressWarning(store: store) ?? "")
        }
    }

    private var title: String {
        switch viewModel.phase {
        case .assign: return "School Year Rollover"
        case .review: return "Review Rollover"
        case .done: return "Rollover Applied"
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            switch viewModel.phase {
            case .assign:
                Button("Cancel") { dismiss() }
            case .review:
                Button("Back") { viewModel.phase = .assign }
            case .done:
                EmptyView()
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            switch viewModel.phase {
            case .assign:
                Button("Review…") { viewModel.phase = .review }
                    .disabled(!viewModel.canReview(context: viewContext, store: store))
            case .review:
                Button(viewModel.applyButtonTitle) {
                    if viewModel.closesYearInProgress(store: store) {
                        confirmingYearInProgress = true
                    } else {
                        viewModel.apply(context: viewContext, store: store)
                    }
                }
            case .done:
                Button("Done") { dismiss() }
            }
        }
    }

    // MARK: - Assign

    private var assignPhase: some View {
        List {
            Section {
                DatePicker("Effective date", selection: $viewModel.plan.effectiveDate, displayedComponents: .date)
                Toggle("Log an observation for each change", isOn: $viewModel.plan.writeNotes)
                yearInProgressRow
            } footer: {
                effectiveDateFooter
            }

            RolloverCarryOverSection(viewModel: viewModel, store: store)

            ForEach(viewModel.studentsByLevel, id: \.level) { group in
                Section {
                    ForEach(group.students, id: \.objectID) { student in
                        assignRow(for: student)
                    }
                } header: {
                    HStack {
                        Text(group.level.shortTitle)
                        Spacer()
                        bulkMenu(for: group.level)
                    }
                }
            }
        }
    }

    private func assignRow(for student: CDStudent) -> some View {
        HStack {
            Text(student.fullName)
            Spacer()
            outcomeMenu(for: student)
        }
    }

    private func outcomeMenu(for student: CDStudent) -> some View {
        Menu {
            outcomeButtons(currentLevel: student.level) { outcome in
                viewModel.setOutcome(outcome, for: student)
            }
        } label: {
            outcomeLabel(viewModel.outcome(for: student))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    private func bulkMenu(for level: CDStudent.Level) -> some View {
        Menu {
            outcomeButtons(currentLevel: level) { outcome in
                viewModel.bulkAssign(outcome, toLevel: level)
            }
        } label: {
            Label("Set All", systemImage: "checklist")
                .font(.caption)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    /// The shared outcome choices for a student (or a whole level): stay, promote to
    /// each other level (natural next level first), transfer, withdraw.
    @ViewBuilder
    private func outcomeButtons(
        currentLevel: CDStudent.Level,
        onSelect: @escaping (RolloverOutcome) -> Void
    ) -> some View {
        Button(RolloverOutcome.stay.label) { onSelect(.stay) }
        Divider()
        ForEach(promotionTargets(from: currentLevel), id: \.self) { target in
            Button("Promote to \(target.rawValue)") { onSelect(.promote(to: target)) }
        }
        Divider()
        Button(RolloverOutcome.transfer.label) { onSelect(.transfer) }
        Button(RolloverOutcome.withdraw.label, role: .destructive) { onSelect(.withdraw) }
    }

    /// The natural next level first, then any other levels the teacher might need.
    private func promotionTargets(from level: CDStudent.Level) -> [CDStudent.Level] {
        var targets: [CDStudent.Level] = []
        if let suggested = level.suggestedPromotionTarget {
            targets.append(suggested)
        }
        for other in CDStudent.Level.allCases where other != level && !targets.contains(other) {
            targets.append(other)
        }
        return targets
    }

    private func outcomeLabel(_ outcome: RolloverOutcome) -> some View {
        HStack(spacing: 4) {
            Text(outcome.label)
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption2.weight(.semibold))
        }
        .font(AppTheme.ScaledFont.captionSemibold)
        .foregroundStyle(outcomeColor(outcome))
    }

    private func outcomeColor(_ outcome: RolloverOutcome) -> Color {
        switch outcome {
        case .stay: return .secondary
        case .promote: return .accentColor
        case .transfer: return .indigo
        case .withdraw: return .gray
        }
    }

    // MARK: - Review

    private var reviewPhase: some View {
        List {
            Section {
                Label(viewModel.summary.text, systemImage: "person.3.sequence")
                    .font(AppTheme.ScaledFont.calloutSemibold)
                Text("Effective \(DateFormatters.mediumDate.string(from: viewModel.plan.effectiveDate))"
                     + (viewModel.plan.writeNotes ? " · observations will be logged" : ""))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                departureEffects
                yearInProgressRow
            } footer: {
                effectiveDateFooter
            }

            reviewSections
        }
    }

    @ViewBuilder
    private var reviewSections: some View {
        ForEach(reviewBuckets, id: \.title) { bucket in
            if !bucket.students.isEmpty {
                Section(bucket.title) {
                    ForEach(bucket.students, id: \.objectID) { student in
                        Text(student.fullName)
                    }
                }
            }
        }
    }

    private var reviewBuckets: [(title: String, students: [CDStudent])] {
        var buckets: [(String, [CDStudent])] = []
        for level in CDStudent.Level.allCases {
            let promoted = viewModel.students(with: .promote(to: level))
            if !promoted.isEmpty {
                buckets.append(("Promote to \(level.shortTitle)", promoted))
            }
        }
        buckets.append(("Transfer Out", viewModel.students(with: .transfer)))
        buckets.append(("Withdraw", viewModel.students(with: .withdraw)))
        buckets.append(("Staying", viewModel.students(with: .stay)))
        return buckets
    }

}

// MARK: - Done

/// The applied screen, kept out of the main struct so it stays inside the
/// 250-line type-body limit.
private extension SchoolYearRolloverView {
    var donePhase: some View {
        List {
            Section {
                Label {
                    Text(viewModel.appliedSummaryText)
                        .font(AppTheme.ScaledFont.calloutSemibold)
                } icon: {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }

            if !viewModel.departingStudents.isEmpty {
                Section {
                    ForEach(viewModel.departingStudents, id: \.objectID) { student in
                        departingRow(for: student)
                    }
                } header: {
                    Text("Departing Students")
                }
            }
        }
    }

    func departingRow(for student: CDStudent) -> some View {
        Text(student.fullName)
    }
}

/// The effective date's footer, what the date means for the lens, and the plain
/// warning row when it falls inside the year still under way (2026-10-11 hunt, #35).
private extension SchoolYearRolloverView {
    /// The warning, as a row of its own: in the footer it ran off the
    /// sheet's edge on one line instead of wrapping.
    @ViewBuilder
    var yearInProgressRow: some View {
        if let warning = viewModel.yearInProgressWarning(store: store) {
            Label(warning, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    var effectiveDateFooter: some View {
        Text(viewModel.lensFootnote(store: store))
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Departure Effects

/// What applying the plan does to departing children beyond their enrolment:
/// they come off lessons still to be given, and their year plans stop
/// pencilling in lessons they will not be here for. Both are stated on the
/// review step so the rollover never changes more than the guide expects.
private extension SchoolYearRolloverView {
    @ViewBuilder
    var departureEffects: some View {
        // One count for the whole step: it reads the store for every
        // departing and continuing child, and used to run three times a draw.
        let counts = viewModel.carryOverCounts(context: viewContext, store: store)
        let futurePlans = counts.futurePlansForDeparting
        if futurePlans > 0 {
            footnoteLabel(
                "Departing children come off \(futurePlans) planned "
                    + (futurePlans == 1 ? "lesson" : "lessons") + " not yet given",
                icon: "calendar.badge.minus"
            )
        }
        let entries = counts.yearPlanEntriesForDeparting
        if entries > 0 {
            footnoteLabel(
                "\(entries) year-plan " + (entries == 1 ? "entry" : "entries")
                    + " for departing children marked skipped, not deleted",
                icon: "calendar.badge.checkmark"
            )
        }
        carryOverEffects(counts)
    }

    /// The carried-over choice, counted before it is committed: the guide sees
    /// exactly how many of last year's intentions move and how many retire.
    @ViewBuilder
    func carryOverEffects(_ counts: RolloverSummary) -> some View {
        if counts.carriedOverToRedate > 0 {
            let landing = viewModel.carryOverLandingDate(store: store, context: viewContext)
            footnoteLabel(
                "Re-dating \(counts.carriedOverToRedate) carried-over year-plan "
                    + (counts.carriedOverToRedate == 1 ? "entry" : "entries") + " for "
                    + "\(counts.carriedOverRedateChildren) "
                    + (counts.carriedOverRedateChildren == 1 ? "child" : "children")
                    + ", starting \(DateFormatters.mediumDate.string(from: landing))",
                icon: "calendar.badge.plus"
            )
        }
        if counts.carriedOverToSkip > 0 {
            footnoteLabel(
                "Skipping \(counts.carriedOverToSkip) carried-over year-plan "
                    + (counts.carriedOverToSkip == 1 ? "entry" : "entries") + " for "
                    + "\(counts.carriedOverSkipChildren) "
                    + (counts.carriedOverSkipChildren == 1 ? "child" : "children"),
                icon: "calendar.badge.minus"
            )
        }
    }

    func footnoteLabel(_ text: String, icon: String) -> some View {
        Label(text, systemImage: icon)
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}
