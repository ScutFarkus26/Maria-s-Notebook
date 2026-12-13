// TodayGivenWithoutWorkSection.swift
// Wrap-up's "Given today, no work set" (plan "Giving a lesson", step 7):
// each lesson given today that made no practice or follow-up, with Add
// work…, which opens "How did it go?" on it again. Nothing shows when every
// lesson given today has its work (`LessonSweep.givenWithoutWork`).

import SwiftUI

struct TodayGivenWithoutWorkSection: View {
    let rows: [LessonSweep.Row]
    let onAddWork: (LessonSweep.Row) -> Void

    var body: some View {
        if !rows.isEmpty {
            Section {
                ForEach(rows) { row in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.lessonName).font(AppTheme.ScaledFont.calloutSemibold)
                            Text(row.childNames)
                                .font(AppTheme.ScaledFont.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 8)
                        Button("Add Work…") { onAddWork(row) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .frame(minHeight: 44)
                            .accessibilityLabel("Add work after \(row.lessonName)")
                    }
                }
            } header: {
                Text("Given today, no work set")
            }
        }
    }
}
