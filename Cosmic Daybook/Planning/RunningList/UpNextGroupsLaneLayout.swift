// UpNextGroupsLaneLayout.swift
// Lays out the Calendar's groups lane: each box full width at its time
// (`UpNextGroupTime`), as tall as its names need, and pushed just below the
// box before it when the two would overlap
// (`UpNextCalendarGroups.stackedTops`).

import SwiftUI

/// The y a group's box would start at, by its time.
nonisolated struct UpNextGroupTime: LayoutValueKey {
    static let defaultValue: CGFloat = 0
}

struct UpNextGroupsLaneLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 120
        let tops = tops(width: width, subviews: subviews)
        let bottom = zip(tops, subviews).map { top, view in
            top + view.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }.max() ?? 0
        return CGSize(width: width, height: max(proposal.height ?? 0, bottom))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let tops = tops(width: bounds.width, subviews: subviews)
        for (top, view) in zip(tops, subviews) {
            view.place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + top), anchor: .topLeading,
                proposal: ProposedViewSize(width: bounds.width, height: nil)
            )
        }
    }

    private func tops(width: CGFloat, subviews: Subviews) -> [CGFloat] {
        let heights = subviews.map { Double($0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height) }
        let times = subviews.map { Double($0[UpNextGroupTime.self]) }
        return UpNextCalendarGroups.stackedTops(times: times, heights: heights).map { CGFloat($0) }
    }
}
