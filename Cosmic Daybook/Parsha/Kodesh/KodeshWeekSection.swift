// KodeshWeekSection.swift
// The This week sheet's Kodesh section (plan "Jewish school add-on", Kodesh
// schedule): the Kodesh teacher's groups for each school day of the week,
// who is in each, and who is out. Her blocks are edited in Schedules.

import SwiftUI

struct KodeshWeekSection: View {
    let kodesh: KodeshWeek

    @Environment(\.appRouter) private var appRouter
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Section {
            ForEach(kodesh.days) { day in
                KodeshDayRow(day: day)
            }
            Button("Edit in Schedules", systemImage: "rectangle.split.3x1") {
                dismiss()
                appRouter.navigateTo(.schedules)
            }
        } header: {
            Text("Kodesh with \(kodesh.teacherName)")
        }
    }
}

/// One school day of hers: "Monday", then each group's time, name and children.
struct KodeshDayRow: View {
    let day: KodeshWeek.Day

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(day.date.formatted(.dateTime.weekday(.wide)))
                .font(AppTheme.ScaledFont.bodySemibold)
            if day.teacherIsOut {
                Text("Out that day: her groups don’t meet")
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.orange)
            }
            ForEach(day.groups) { group in
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(group.time) · \(group.title)" + (group.isChanged ? " (changed that day)" : ""))
                        .font(AppTheme.ScaledFont.callout)
                    if !group.children.isEmpty {
                        Text(group.children.joined(separator: ", "))
                            .font(AppTheme.ScaledFont.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if !day.childrenOut.isEmpty {
                Text("Out: " + day.childrenOut.joined(separator: ", "))
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
    }
}
