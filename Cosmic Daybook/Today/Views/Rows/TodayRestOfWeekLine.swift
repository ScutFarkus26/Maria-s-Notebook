// TodayRestOfWeekLine.swift
// Up next's rest of the week on Today, as one line under Who's next (Danny's
// pick of 2026-12-10, "Rest of the week" board): how many lessons each coming
// school day holds, and a button that opens the Week grid, where the lesson
// names are. The day tiles that stood here are gone.

import SwiftUI

enum TodayRestOfWeek {
    /// "5 Fri · 1 Mon · 1 Tue", the school days with lessons in the preview;
    /// "Nothing planned yet" when none has any.
    static func line(_ tiles: [UpNextTodayModel.PreviewTile]) -> String {
        let days = tiles.filter { $0.isSchoolDay && $0.lessonCount > 0 }
        guard !days.isEmpty else { return "Nothing planned yet" }
        return days.map { tile in
            "\(tile.lessonCount) \(tile.id.formatted(.dateTime.weekday(.abbreviated)))"
        }.joined(separator: " · ")
    }
}

struct TodayRestOfWeekLine: View {
    let days: String
    /// "First in line Fri: Maya S", or empty.
    let firstInLine: String
    let openWeekGrid: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Rest of the week: \(days)")
                    .font(AppTheme.ScaledFont.callout)
                    .fixedSize(horizontal: false, vertical: true)
                if !firstInLine.isEmpty {
                    Text(firstInLine)
                        .font(AppTheme.ScaledFont.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Button("Week Grid", action: openWeekGrid)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityHint("Opens the week ahead, by child and subject")
        }
    }
}
