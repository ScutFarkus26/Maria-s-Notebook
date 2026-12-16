// TodayViewDayAhead.swift
// The Lessons section on a day ahead (2026-12-15, "why are no lessons planned
// for tomorrow?"): Up next adds a day's lessons to the calendar on its
// morning, so a later day holds only its meetings and set plans. Below them,
// Today shows Up next's plan for that day (`TodayViewModel.dayAheadPreview`),
// read only, with the times it expects; with no plan either, a line says why.

import SwiftUI

extension TodayView {

    /// Today stepped forward to a later day.
    var isDayAhead: Bool {
        AppCalendar.startOfDay(viewModel.date) > AppCalendar.startOfDay(Date())
    }

    /// Up next's plan for a day ahead: a heading, then each lesson with its
    /// time, in gray, since none is on the calendar yet. Nothing on today.
    @ViewBuilder
    var dayAheadPreviewRows: some View {
        let lessons = isDayAhead ? viewModel.dayAheadPreview : []
        if !lessons.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text("Up next's plan")
                    .font(AppTheme.ScaledFont.captionSemibold)
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .tracking(0.8)
                Text("Added to the calendar that morning, when your Mac opens Today. Times are estimates.")
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.tertiary)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 14, leading: 20, bottom: 2, trailing: 20))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(lessons) { lesson in
                dayAheadPreviewRow(lesson)
            }
        }
    }

    private func dayAheadPreviewRow(_ lesson: ReadyForTomorrow.Lesson) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(lesson.start.map { UpNextRunningWords.time($0) } ?? "Later")
                .font(AppTheme.ScaledFont.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 44, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(lesson.name)
                    .font(AppTheme.ScaledFont.callout)
                    .foregroundStyle(.secondary)
                if !lesson.childNames.isEmpty {
                    Text(lesson.childNames)
                        .font(AppTheme.ScaledFont.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 0)
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Planned by Up next: \(lesson.name), \(lesson.childNames), \(lesson.timeText)")
    }

    /// "2 lessons from Up next" for a half on a day ahead; empty otherwise.
    func dayAheadPreviewCount(in half: DayPeriod) -> String {
        guard isDayAhead else { return "" }
        let count = viewModel.dayAheadPreview.count { lesson in
            guard let start = lesson.start else { return half == .afternoon }
            return (start < ScheduleDayHalf.noon) == (half == .morning)
        }
        return count == 0 ? "" : UpNextWords.count(count, "lesson", "lessons") + " from Up next"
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
