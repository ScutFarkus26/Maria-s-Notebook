// TodayViewMergedClassBlock.swift
// The teal block on Today's Lessons list for the teacher's time with the
// other class (plan "Merged classes add-on"; mockups Main and TodayMini,
// the Mac and the iPad mini alike): its lessons are drawn on a teal
// background, the first under the line "With the adolescents 10:15–11:00".
// A time with no lesson in it yet shows as a teal line under its half's
// heading. Rows only change their look, so the list's drag order is the
// same; a lesson inside the block isn't dragged out of it.

import SwiftUI

extension TodayView {

    /// The teal of the block.
    static let mergedClassTint = Color.teal

    /// The block a lesson row sits in, if any.
    func mergedClassBlock(for item: AgendaItem) -> TodayMergedClassBlock? {
        guard case .lesson = item else { return nil }
        return viewModel.mergedClassBlocks.block(holding: item.id)
    }

    /// The row's background: teal inside a block, else the usual one.
    func agendaRowBackground(for item: AgendaItem) -> Color? {
        mergedClassBlock(for: item) == nil
            ? pagesSelectionBackground(for: item)
            : pagesSelectionBackground(for: item) ?? Self.mergedClassTint.opacity(0.14)
    }

    /// A lesson row, under the block's heading when it is the block's first.
    @ViewBuilder
    func agendaRowInBlock(for item: AgendaItem, isNext: Bool) -> some View {
        if let block = mergedClassBlock(for: item), isFirstInBlock(item, block: block) {
            VStack(alignment: .leading, spacing: 6) {
                mergedClassHeading(block)
                agendaRow(for: item, isNext: isNext)
            }
        } else {
            agendaRow(for: item, isNext: isNext)
        }
    }

    /// Whether `item` is the first row of `block` in the list as drawn.
    private func isFirstInBlock(_ item: AgendaItem, block: TodayMergedClassBlock) -> Bool {
        for row in halfRows {
            if case .item(let other) = row.row, block.lessonIDs.contains(other.id) {
                return other.id == item.id
            }
        }
        return false
    }

    /// "With the adolescents 10:15–11:00".
    func mergedClassHeading(_ block: TodayMergedClassBlock) -> some View {
        Label(block.heading, systemImage: "person.2.square.stack")
            .font(AppTheme.ScaledFont.captionSemibold)
            .foregroundStyle(Self.mergedClassTint)
            .accessibilityAddTraits(.isHeader)
    }

    /// The half's blocks with no lesson in them yet, as teal lines under its heading.
    @ViewBuilder
    func emptyMergedClassBlocks(in half: DayPeriod) -> some View {
        ForEach(viewModel.mergedClassBlocks.filter { $0.half == half && $0.lessonIDs.isEmpty }) { block in
            mergedClassHeading(block)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Self.mergedClassTint.opacity(0.14), in: Capsule())
        }
    }
}
