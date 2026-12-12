// ClassGridChecklistView+Bands.swift
// The grid's two grouping rows: the sequence band ("Preliminary · 10 lessons"), which
// folds its lessons away and moves up or down from its menu, and the light section
// caption ("Stamp Game") inside it.
// Neutral greys, never the accent: blue is the ladder's "started".

import SwiftUI

extension ClassGridChecklistView {

    /// A strand's lessons given to each child (Presented or beyond on the
    /// ladder), and how many children have them all.
    struct StrandSummary {
        var given: [UUID: Int] = [:]
        var doneCount = 0
    }

    func strandSummary(lessons: [CDLesson], students: [CDStudent]) -> StrandSummary {
        var summary = StrandSummary()
        for student in students {
            guard let id = student.id else { continue }
            let given = lessons.reduce(0) { count, lesson in
                (viewModel.state(for: student, lesson: lesson)?.displayStatus ?? .notReady) >= .presented
                    ? count + 1 : count
            }
            summary.given[id] = given
            if !lessons.isEmpty, given == lessons.count { summary.doneCount += 1 }
        }
        return summary
    }

    /// How a strand's name is compared with Up next's current strands.
    func strandKey(_ name: String) -> String {
        ChecklistCollapsedSequences.key(for: name)
    }

    /// A band's fill: the grid's surface with a faint grey over it. Opaque, so the
    /// sticky half reads cleanly where it slides over the rest of the row.
    private var bandFill: some View {
        ZStack {
            gridSurface
            ChecklistGridMetrics.bandFill
        }
    }

    /// Top-level grouping — "Preliminary", "Early Work" — with a chevron that folds
    /// its lessons away (remembered per area) and how many lessons it holds. A heavier
    /// rule above it marks the seam however far the grid is scrolled. An empty name is
    /// the band for lessons not yet filed under a sequence, called "Other" here and on
    /// the scope-and-sequence map alike.
    func sequenceRow(
        name: String, lessons: [CDLesson], isCollapsed: Bool, students: [CDStudent], metrics: ChecklistGridMetrics
    ) -> some View {
        let lessonCount = lessons.count
        let studentCount = students.count
        let summary = strandSummary(lessons: lessons, students: students)
        let height = metrics.sequenceBandHeight
        let title = name.isEmpty ? "Other" : name
        let count = "\(lessonCount) lesson\(lessonCount == 1 ? "" : "s")"
        // While a search narrows the rows every band is open, so the fold does nothing.
        let canFold = !viewModel.isSearchingLessons
        // The iPhone's 132-pt name column is too narrow for a band's name and count, so
        // there the band's label runs on past it.
        let labelWidth = metrics.isRegular
            ? metrics.lessonColumnWidth
            : min(metrics.rowWidth(studentCount: studentCount), metrics.lessonColumnWidth * 2)
        return HStack(spacing: 0) {
            StickyLeftItem(width: labelWidth, height: height) {
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        viewModel.toggleCollapsed(name)
                    }
                } label: {
                    sequenceLabel(
                        title: title, count: count, isCollapsed: isCollapsed, canFold: canFold,
                        width: labelWidth, metrics: metrics
                    )
                }
                .buttonStyle(.plain)
                .contextMenu { sequenceMoveButtons(name) }
                .allowsHitTesting(canFold)
                .help(canFold ? (isCollapsed ? "Show \(title)'s lessons" : "Hide \(title)'s lessons") : title)
                .accessibilityLabel("\(title), \(count)")
                .accessibilityValue(canFold ? (isCollapsed ? "Collapsed" : "Expanded") : "")
                .accessibilityAddTraits(.isHeader)
                .accessibilityAction(named: "Move Up") { moveSequence(name, by: -1) }
                .accessibilityAction(named: "Move Down") { moveSequence(name, by: 1) }
            }

            if metrics.isRegular {
                // A pill per child: lessons given in the strand, a check when it's
                // all given, a ring when it's her current Up next strand.
                HStack(spacing: 0) {
                    ForEach(students) { student in
                        let given = student.id.flatMap { summary.given[$0] } ?? 0
                        ChecklistStrandPill(
                            given: given, total: lessonCount,
                            isCurrent: student.id.map { currentStrands[$0]?.contains(strandKey(name)) == true } ?? false
                        )
                        .frame(width: metrics.studentColumnWidth, height: height)
                    }
                    if metrics.classColumnWidth > 0 {
                        Text("\(summary.doneCount) done")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.leading, 14)
                            .frame(width: metrics.classColumnWidth, height: height, alignment: .leading)
                    }
                }
                .background(bandFill)
            } else {
                bandFill
                    .frame(width: metrics.rowWidth(studentCount: studentCount) - labelWidth, height: height)
            }
        }
        .overlay(alignment: .top) {
            ChecklistGridMetrics.blockRule
                .frame(height: 1)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .bottom) {
            ChecklistGridMetrics.hairline
                .frame(height: 0.5)
                .allowsHitTesting(false)
        }
    }

    /// The band's right-click (long-press on iPad and iPhone) menu: move this sub-area
    /// up or down past its neighbor. Saved as the area's sub-area order, which the
    /// Lessons map and the MCP tools follow too.
    @ViewBuilder
    private func sequenceMoveButtons(_ name: String) -> some View {
        Button("Move Up", systemImage: "arrow.up") { moveSequence(name, by: -1) }
            .disabled(!viewModel.canMoveSequence(name, by: -1))
        Button("Move Down", systemImage: "arrow.down") { moveSequence(name, by: 1) }
            .disabled(!viewModel.canMoveSequence(name, by: 1))
    }

    private func moveSequence(_ name: String, by step: Int) {
        withAnimation(.snappy(duration: 0.2)) {
            viewModel.moveSequence(name, by: step)
        }
    }

    /// Chevron, name, lesson count.
    private func sequenceLabel( // swiftlint:disable:this function_parameter_count
        title: String, count: String, isCollapsed: Bool, canFold: Bool, width: CGFloat, metrics: ChecklistGridMetrics
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                .opacity(canFold ? 1 : 0)
            Text(title)
                .font(.system(.subheadline).weight(.bold))
                .lineLimit(1)
            Text(count)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .layoutPriority(-1)
            Spacer(minLength: 0)
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(width: width, height: metrics.sequenceBandHeight, alignment: .leading)
        .background(bandFill)
        .contentShape(Rectangle())
    }

    /// Second-level grouping inside a sequence — "Chains", "Stamp Game": a light
    /// caption sitting on the rows below it, no fill.
    func sectionRow(name: String, studentCount: Int, metrics: ChecklistGridMetrics) -> some View {
        let height = metrics.sectionCaptionHeight
        return HStack(spacing: 0) {
            StickyLeftItem(width: metrics.lessonColumnWidth, height: height) {
                Text(name.isEmpty ? "Other" : name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.leading, metrics.isRegular ? 32 : 24)
                    .padding(.trailing, 8)
                    .padding(.bottom, 4)
                    .frame(width: metrics.lessonColumnWidth, height: height, alignment: .bottomLeading)
                    .background(gridSurface)
                    .accessibilityAddTraits(.isHeader)
            }

            gridSurface
                .frame(width: metrics.rowWidth(studentCount: studentCount) - metrics.lessonColumnWidth, height: height)
        }
    }
}
