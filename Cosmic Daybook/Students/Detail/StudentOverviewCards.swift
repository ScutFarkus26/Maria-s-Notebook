// StudentOverviewCards.swift
// The cards the Overview tab is built from (`StudentOverviewTab`).

import SwiftUI

/// One titled card of the Overview.
struct OverviewCard<Content: View>: View {
    let title: String?
    @ViewBuilder var content: () -> Content

    @Environment(\.overviewCardFillsHeight) private var fillsHeight

    var body: some View {
        CardContainer(padding: 14) {
            VStack(alignment: .leading, spacing: 6) {
                if let title {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                }
                content()
            }
            // Its lines wrap to their full height rather than truncate early.
            .fixedSize(horizontal: false, vertical: true)
            // Side by side, it fills its height too, so the two cards of a
            // pair match. Stacked, it keeps its own height (filling there
            // squeezed its lines to one).
            .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .topLeading)
        }
    }
}

/// One area of the strip: its name, when she last had a lesson in it and
/// her next one. Five school days without one flags it with a warning sign
/// and darker orange words, so it doesn't rest on color alone.
struct AreaTileView: View {
    let tile: StudentOverviewSummary.AreaTile

    /// Darker than the system orange, so the words read on a light card.
    /// The Learning tab's overdue strands wear it too.
    static let overdue = Color(
        light: Color(red: 0.70, green: 0.30, blue: 0.0),
        dark: Color(red: 1.0, green: 0.62, blue: 0.28)
    )

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(tile.area)
                .font(.subheadline.weight(.semibold))
            HStack(spacing: 3) {
                if tile.isOverdue {
                    Text("⚠")
                        .accessibilityHidden(true)
                }
                Text(tile.lastGiven.map { StudentOverviewWords.day($0) } ?? "none yet")
            }
            .font(.caption)
            .foregroundStyle(tile.isOverdue ? Self.overdue : .secondary)
            .fontWeight(tile.isOverdue ? .semibold : .regular)
            if let next = tile.next {
                Text("next: \(StudentOverviewWords.day(next))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(
            (tile.isOverdue ? Self.overdue : Color.primary).opacity(tile.isOverdue ? 0.10 : 0.04),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        var text = tile.area + ": "
        text += tile.lastGiven.map { "last lesson " + StudentOverviewWords.day($0) } ?? "no lesson yet"
        if tile.isOverdue { text += ", overdue" }
        if let next = tile.next { text += ", next " + StudentOverviewWords.day(next) }
        return text
    }
}

extension EnvironmentValues {
    /// True inside a side-by-side pair of Overview cards (`StudentOverviewTab.pair`).
    @Entry var overviewCardFillsHeight = false
}
