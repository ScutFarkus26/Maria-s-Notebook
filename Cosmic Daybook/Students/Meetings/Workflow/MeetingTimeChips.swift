// MeetingTimeChips.swift
// The time row of a meeting's booking (plan "Meetings at times"): No set
// time (the default: Today puts it in a free gap), the child's first free
// 10-minute stretches that day as chips, and Other… for any time. Used by
// Add › Meeting, a child's Meeting › Schedule, and a meeting row's Change
// time and Move to another day.

import CoreData
import SwiftUI

struct MeetingTimeChips: View {
    let studentID: UUID?
    let day: Date
    @Binding var minute: Int?
    /// Up next's running list, when the caller has one; else read here.
    var list: UpNextRunningList?

    @Environment(\.managedObjectContext) private var viewContext
    @State private var free: [Int] = []
    @State private var showsOther = false
    @State private var other = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Time")
                .font(AppTheme.ScaledFont.captionSemibold)
                .foregroundStyle(.secondary)
            FlowLayout(spacing: 6) {
                chip("No set time", isOn: minute == nil) { minute = nil; showsOther = false }
                ForEach(free, id: \.self) { start in
                    chip(MeetingTime.words(start), isOn: minute == start) { minute = start; showsOther = false }
                }
                if let minute, !free.contains(minute) {
                    chip(MeetingTime.words(minute), isOn: true) {}
                }
                chip("Other…", isOn: showsOther) {
                    showsOther.toggle()
                    if showsOther { other = MeetingTime.date(day: day, minute: minute ?? free.first ?? 10 * 60) }
                }
            }
            if showsOther {
                DatePicker("Start", selection: $other, displayedComponents: .hourAndMinute)
                    .onChange(of: other) { _, new in
                        let parts = AppCalendar.shared.dateComponents([.hour, .minute], from: new)
                        let picked = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
                        minute = picked > 0 ? picked : nil
                    }
            }
            Text(caption)
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(.secondary)
        }
        .task(id: TaskKey(studentID: studentID, day: AppCalendar.startOfDay(day))) { readFreeTimes() }
    }

    private var caption: String {
        if minute != nil { return "10 minutes, pinned: Up next plans lessons around it." }
        if studentID == nil { return "10 minutes. Today puts it in a free gap." }
        return free.isEmpty
            ? "10 minutes. No free time that day yet; Today will say so."
            : "10 minutes. Today puts it in a free gap."
    }

    private struct TaskKey: Hashable {
        let studentID: UUID?
        let day: Date
    }

    private func readFreeTimes() {
        guard let studentID else {
            free = []
            return
        }
        let list = list ?? ReadyForTomorrow.readOnlyRunningList(context: viewContext)
        let ledger = (UpNextLedger.isSampleClass(viewContext) ? UpNextLedger.sampleClass : .synced)
            .withRecords(in: viewContext)
        free = TodayMeetingTimes.freeStarts(
            for: studentID, on: day, list: list, ledger: ledger, in: viewContext
        )
    }

    private func chip(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(AppTheme.ScaledFont.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .foregroundStyle(isOn ? Color.white : Color.primary)
                .background(isOn ? Color.teal : Color.secondary.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityLabel(title == "Other…" ? "Another time" : title)
    }
}
