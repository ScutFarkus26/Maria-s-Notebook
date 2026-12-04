//
//  TodaySweepViews.swift
//  Cosmic Daybook
//
//  The two pieces Today's lessons list gains in plan "Lessons essentials":
//
//  - The sweep line at the top (step 4): "Before you go: 3 lessons not
//    answered", which opens the end-of-day sweep. It shows when an earlier
//    day has a lesson nobody answered, and from 3 PM for today's as well.
//  - Next up at the bottom (step 5): every lesson waiting with no date,
//    longest wait first, with Add to Today. The first few show; Show All
//    opens the rest.
//

import CoreData
import SwiftUI

/// "Before you go: 3 lessons not answered ›"
struct TodaySweepLine: View {
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "checklist")
                    .foregroundStyle(.orange)
                Text(LessonSweep.title(count: count))
                    .font(AppTheme.ScaledFont.calloutSemibold)
                Spacer(minLength: 8)
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Answers each lesson not yet recorded")
    }
}

/// Next up: the undated plans, longest wait first.
struct TodayNextUpList: View {
    let rows: [NextUpList.Row]
    let onAdd: (NextUpList.Row) -> Void

    @State private var showsAll = false

    var body: some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Next up")
                    .font(AppTheme.ScaledFont.captionSemibold)
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                ForEach(showsAll ? rows : Array(rows.prefix(NextUpList.shownFirst))) { row in
                    rowView(row)
                }
                if rows.count > NextUpList.shownFirst {
                    Button(showsAll ? "Show Fewer" : "Show All \(rows.count)") { showsAll.toggle() }
                        .buttonStyle(.borderless)
                        .font(AppTheme.ScaledFont.caption)
                        .frame(minHeight: 44)
                }
            }
        }
    }

    private func rowView(_ row: NextUpList.Row) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.lessonName)
                    .font(AppTheme.ScaledFont.calloutSemibold)
                Text(row.detail)
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            Button("Add to Today") { onAdd(row) }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .frame(minHeight: 44)
                .accessibilityLabel("Add \(row.lessonName) to today")
        }
    }
}
