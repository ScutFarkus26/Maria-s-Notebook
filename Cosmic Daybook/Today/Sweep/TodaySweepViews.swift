//
//  TodaySweepViews.swift
//  Cosmic Daybook
//
//  Next up (plan "Lessons essentials", step 5): every lesson waiting with
//  no date, longest wait first, with Add to Today. The first few show; Show
//  All opens the rest. The sweep's "Before you go" line is a row of Today's
//  Needs you card now (plan "Today in two halves").
//

import CoreData
import SwiftUI

/// Waiting for a day: the undated plans, longest wait first.
struct TodayNextUpList: View {
    let rows: [NextUpList.Row]
    let onAdd: (NextUpList.Row) -> Void

    @State private var showsAll = false

    var body: some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Waiting for a day")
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
