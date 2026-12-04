// StudentLearningContent.swift
// The Learning tab's body, drawn from a `StudentLearningSummary` in one pass
// (no fetches, no scroll view, so a picture can draw it): strands grouped by
// area on the left, Recent lessons on the right, or below on a narrow pane.

import SwiftUI

struct StudentLearningContent: View {
    let summary: StudentLearningSummary
    let scope: LearningScope
    /// Side by side; a narrow pane stacks Recent lessons under the strands.
    let isWide: Bool
    var today = Date()
    var onOpenStrand: (LearningStrand) -> Void = { _ in }
    var onOpenLesson: (LearningGivenLesson) -> Void = { _ in }
    var onShowAllPast: () -> Void = {}

    /// How many lessons Recent lessons lists before All past lessons.
    static let recentCount = 8

    var body: some View {
        if isWide {
            HStack(alignment: .top, spacing: 24) {
                strandsColumn
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                recentColumn
                    .frame(width: 270)
            }
        } else {
            VStack(alignment: .leading, spacing: 20) {
                strandsColumn
                recentColumn
            }
        }
    }

    // MARK: - Strands

    private struct AreaGroup: Identifiable {
        let area: String
        let strands: [LearningStrand]
        var id: String { ClassGridEngine.filingKey(area) }
    }

    /// The scope's strands, in runs of one area (they arrive in area order).
    private var groups: [AreaGroup] {
        var result: [AreaGroup] = []
        for strand in summary.strands(in: scope) {
            if let last = result.last, last.id == ClassGridEngine.filingKey(strand.area) {
                result[result.count - 1] = AreaGroup(area: last.area, strands: last.strands + [strand])
            } else {
                result.append(AreaGroup(area: strand.area, strands: [strand]))
            }
        }
        return result
    }

    private var strandsColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            LearningLegend()
                .padding(.bottom, 12)
            let groups = groups
            if groups.isEmpty {
                emptyStrands
            } else {
                if isWide {
                    columnHeader
                    Divider()
                }
                ForEach(groups) { group in
                    if !isWide {
                        Text(group.area)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)
                            .padding(.top, 14)
                            .padding(.bottom, 2)
                            .accessibilityAddTraits(.isHeader)
                    }
                    ForEach(Array(group.strands.enumerated()), id: \.element.id) { index, strand in
                        Button {
                            onOpenStrand(strand)
                        } label: {
                            LearningStrandRow(strand: strand, showsArea: index == 0, isWide: isWide)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(strand.accessibilityLabel)
                        .accessibilityHint("Opens her lessons in this strand")
                    }
                    if isWide { Divider() }
                }
            }
        }
    }

    private var columnHeader: some View {
        HStack(spacing: 12) {
            Text("Area").frame(width: LearningStrandRow.areaWidth, alignment: .leading)
            Text("Strand").frame(width: LearningStrandRow.strandWidth, alignment: .leading)
            Text("Progress and what's next")
            Spacer(minLength: 0)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .textCase(.uppercase)
        .padding(.bottom, 6)
        .accessibilityHidden(true)
    }

    private var emptyStrands: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(scope == .thisYear ? "Nothing under way this school year" : "No lessons in the curriculum yet")
                .font(.subheadline.weight(.semibold))
            Text(scope == .thisYear
                 ? "Switch to All 3 years to see every strand."
                 : "Add lessons with a strand, and they appear here.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 12)
    }

    // MARK: - Recent lessons

    private var recentColumn: some View {
        let recent = summary.given(in: scope)
        return CardContainer(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Recent lessons")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .accessibilityAddTraits(.isHeader)
                if recent.isEmpty {
                    Text(scope == .thisYear
                         ? "No lessons given this school year yet."
                         : "No lessons given in these three years.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                ForEach(recent.prefix(Self.recentCount)) { lesson in
                    Button {
                        onOpenLesson(lesson)
                    } label: {
                        LearningGivenRow(lesson: lesson, today: today)
                    }
                    .buttonStyle(.plain)
                }
                if !summary.given.isEmpty {
                    Divider()
                    Button(action: onShowAllPast) {
                        HStack(spacing: 4) {
                            Text("All past lessons")
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .accessibilityHidden(true)
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Pieces

/// One strand: area (on the first of its area), strand, squares and line.
struct LearningStrandRow: View {
    let strand: LearningStrand
    let showsArea: Bool
    let isWide: Bool

    static let areaWidth: CGFloat = 100
    static let strandWidth: CGFloat = 160

    var body: some View {
        Group {
            if isWide {
                HStack(alignment: .top, spacing: 12) {
                    Text(showsArea ? strand.area : "")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: Self.areaWidth, alignment: .leading)
                    Text(strand.sequence)
                        .font(.subheadline)
                        .frame(width: Self.strandWidth, alignment: .leading)
                    progress
                }
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    Text(strand.sequence)
                        .font(.subheadline.weight(.medium))
                    progress
                }
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 5) {
            FlowLayout(spacing: 3) {
                ForEach(strand.steps) { step in
                    LearningSquare(state: step.state)
                }
            }
            LearningStrandLine(strand: strand)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The line under a strand's squares. Overdue wears a warning sign and the
/// Overview's darker orange, so it doesn't rest on color alone.
struct LearningStrandLine: View {
    let strand: LearningStrand

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            if strand.isOverdue {
                Text("⚠")
                    .accessibilityHidden(true)
            }
            Text(strand.line)
        }
        .font(.caption)
        .foregroundStyle(strand.isOverdue ? AreaTileView.overdue : .secondary)
        .fontWeight(strand.isOverdue ? .semibold : .regular)
    }
}

/// One lesson's square. The four states differ by fill and by border:
/// solid, tinted, open with a heavy border, and grey with a thin one.
struct LearningSquare: View {
    let state: LearningStepState

    static let size: CGFloat = 13

    private static let open = Color(light: .white, dark: Color(white: 0.11))

    var body: some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(fill)
            .overlay(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .strokeBorder(border, lineWidth: state == .upNext ? 2 : 1)
            )
            .frame(width: Self.size, height: Self.size)
            .accessibilityHidden(true)
    }

    private var fill: Color {
        switch state {
        case .mastered: .accentColor
        case .given: .accentColor.opacity(0.3)
        case .upNext: Self.open
        case .notYet: .gray.opacity(0.14)
        }
    }

    private var border: Color {
        switch state {
        case .mastered: .accentColor
        case .given: .accentColor.opacity(0.55)
        case .upNext: .accentColor
        case .notYet: .gray.opacity(0.5)
        }
    }
}

/// Mastered · Given, practicing · Up next · Not yet.
struct LearningLegend: View {
    var body: some View {
        FlowLayout(spacing: 14) {
            ForEach([LearningStepState.mastered, .given, .upNext, .notYet], id: \.self) { state in
                HStack(spacing: 5) {
                    LearningSquare(state: state)
                    Text(state.legend)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Squares: mastered, given and practicing, up next, not yet")
    }
}

/// A lesson she was given: its name over "Math · Dec 2 · group of 4".
struct LearningGivenRow: View {
    let lesson: LearningGivenLesson
    var today = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(lesson.name)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
            Text(lesson.detail(today: today))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
