// TodayViewDayAheadEmpty.swift
// The Lessons section's empty line on a day ahead (2026-12-15, "why are no
// lessons planned for tomorrow?"): a later day shows only what is already on
// the calendar, since Up next adds a day's lessons on its morning. It says so,
// and on the next school day opens "Ready for <day>" with the preview.

import SwiftUI

extension TodayView {

    /// Today stepped forward to a later day.
    var isDayAhead: Bool {
        AppCalendar.startOfDay(viewModel.date) > AppCalendar.startOfDay(Date())
    }

    /// A day ahead has only what is already on the calendar: Up next adds
    /// its lessons on the morning of the day (`UpNextTodayModel.refresh`).
    /// The next school day's preview is a tap away in "Ready for <day>".
    @ViewBuilder
    var dayAheadEmptyState: some View {
        let isNextSchoolDay = AppCalendar.shared.isDate(
            viewModel.date, inSameDayAs: nextSchoolDaySync(after: Date())
        )
        VStack(alignment: .leading, spacing: 6) {
            Text("No lessons on the calendar yet. Up next adds this day's lessons that morning.")
                .font(AppTheme.ScaledFont.callout)
                .foregroundStyle(.secondary)
            if isNextSchoolDay {
                Button("See what's planned") {
                    activeSheet = .readyForNext
                }
                .buttonStyle(.borderless)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20))
    }
}
