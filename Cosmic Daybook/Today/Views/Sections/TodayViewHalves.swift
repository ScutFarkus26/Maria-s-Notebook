// TodayViewHalves.swift
// The Lessons list's two halves on screen (plan "Today in two halves", step
// 2): a heading row for Morning and one for Afternoon among the lessons, in
// one list so a lesson can be dragged across (`TodayDayHalves`).

import SwiftUI

extension TodayView {

    /// A row of the Lessons list: a half's heading, or a lesson.
    struct HalfRow: Identifiable {
        let id: String
        let row: TodayDayHalves.Row<AgendaItem>
    }

    /// The Lessons list's rows: Morning, its lessons, Afternoon, its lessons.
    var halfRows: [HalfRow] {
        TodayDayHalves.rows(viewModel.halves).map { row in
            switch row {
            case .heading(let half): HalfRow(id: "half-\(half.label)", row: row)
            case .item(let item): HalfRow(id: item.id.uuidString, row: row)
            }
        }
    }

    func isGiven(_ item: AgendaItem) -> Bool {
        switch item {
        case .lesson(let assignment): return assignment.isPresented
        case .metMeeting: return true
        default: return false
        }
    }

    /// "MORNING · 5 lessons, 1 meeting", with Up next's summary under the morning's.
    func halfHeading(_ half: DayPeriod) -> some View {
        let rows = viewModel.halves[half]
        let meetings = rows.count { row in
            switch row {
            case .meeting, .metMeeting: true
            default: false
            }
        }
        let summary = half == .morning && viewModel.upNext.isActive ? viewModel.upNext.summary : ""
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(half.label)
                    .font(AppTheme.ScaledFont.captionSemibold)
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .tracking(0.8)
                Spacer(minLength: 8)
                Text(TodayDayHalves.countLine(rows.count - meetings, meetings: meetings))
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.tertiary)
            }
            if !summary.isEmpty {
                Text(summary)
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.secondary)
            }
            emptyMergedClassBlocks(in: half)
        }
        .listRowBackground(Color.clear)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
