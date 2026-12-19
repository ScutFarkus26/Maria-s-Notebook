//
//  SchedulesDayTimesRow.swift
//  Cosmic Daybook
//
//  Under Settings › Schedules' week: the selected day's start and clean-up,
//  with a button to give that one day times of its own (a science day, an
//  early dismissal) or put back the usual ones. The change goes away after
//  its day (`UpNextLedger.setDayTimes`).
//

import SwiftUI

struct SchedulesDayTimesRow: View {
    let day: Date
    let times: UpNextLedger.DayTimes
    let hasOwnTimes: Bool
    /// New times for the day, or nil for the usual ones.
    let onChange: (UpNextLedger.DayTimes?) -> Void

    @State private var editing = false
    @State private var draft = UpNextLedger.DayTimes.standard

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                words
                Spacer(minLength: 8)
                changeButton
            }
            VStack(alignment: .leading, spacing: 6) {
                words
                changeButton
            }
        }
        .popover(isPresented: $editing) { editor }
    }

    private var words: some View {
        HStack(spacing: 8) {
            Text(day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                .font(.callout.weight(.semibold))
            Text("Lessons \(TimetableDay.clockText(times.start)) to \(TimetableDay.clockText(times.cleanUp))")
                .font(.callout)
                .foregroundStyle(hasOwnTimes ? Color.orange : .secondary)
        }
        .fixedSize()
    }

    private var changeButton: some View {
        Button("Change This Day's Times…") {
            draft = times
            editing = true
        }
        .controlSize(.small)
        .fixedSize()
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                .font(.headline)
            DatePicker("Lessons start", selection: binding(\.start), displayedComponents: .hourAndMinute)
            DatePicker("Clean-up", selection: binding(\.cleanUp), displayedComponents: .hourAndMinute)
            if draft.start >= draft.cleanUp {
                Text("Lessons have to start before clean-up.")
                    .font(.caption).foregroundStyle(.orange)
            }
            HStack {
                if hasOwnTimes {
                    Button("Use the Usual Times") {
                        editing = false
                        onChange(nil)
                    }
                }
                Spacer()
                Button("Change That Day") {
                    editing = false
                    onChange(draft)
                }
                .buttonStyle(.borderedProminent)
                .disabled(draft.start >= draft.cleanUp)
            }
            Text("Only on this day. Usually you just tell Claude: \"start at 9 today\".")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding()
        .frame(minWidth: 300)
        .presentationCompactAdaptation(.popover)
    }

    private func binding(_ part: WritableKeyPath<UpNextLedger.DayTimes, Int>) -> Binding<Date> {
        Binding(
            get: { SchedulesSettingsTime.date(minute: draft[keyPath: part]) },
            set: { draft[keyPath: part] = SchedulesSettingsTime.minute(of: $0) }
        )
    }
}
