// UpNextTodaySections.swift
// Up next's running list on Today (plan "Up next running list", step 7).
// While teaching: today's lessons not given yet with the times they will
// probably happen, then "If there's time" with the next two. In Wrap-up:
// "Tomorrow starts with", the first lessons of the next school day. Both are
// sections of Today's own list and read the Up next model Today already keeps.

import SwiftUI

struct UpNextTodaySections: View {
    let model: UpNextTodayModel
    /// Moves when Today reloads, so the times are worked out again.
    let reloadToken: Int

    @Environment(\.managedObjectContext) private var viewContext
    @State private var list = UpNextRunningList.empty

    var body: some View {
        teaching
        .task(id: reloadToken) {
            // Again once a minute: "no earlier than now" moves with the clock,
            // and a Start or Claude's rearranging moves the times.
            while !Task.isCancelled {
                list = UpNextRunningListBuilder.build(from: model, context: viewContext)
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    @ViewBuilder
    private var teaching: some View {
        if !list.todayOpen.isEmpty {
            Section {
                ForEach(list.todayOpen) { row in line(row) }
            } header: {
                Text("Up next times")
            } footer: {
                Text("Estimates; they move by themselves as lessons start and are given.")
            }
        }
        if !list.extras.isEmpty {
            Section("If there's time") {
                ForEach(list.extras) { row in line(row, showsTime: false) }
            }
        }
    }

    private func line(_ row: UpNextRunningRow, showsTime: Bool = true) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if showsTime {
                Text(UpNextRunningWords.time(of: row.timed))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 52, alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(row.lessonName)
                Text(row.childNames).font(AppTheme.ScaledFont.caption).foregroundStyle(.secondary)
            }
            if row.isStarted {
                Spacer()
                Text("Started").font(AppTheme.ScaledFont.captionSmall).foregroundStyle(.orange)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
