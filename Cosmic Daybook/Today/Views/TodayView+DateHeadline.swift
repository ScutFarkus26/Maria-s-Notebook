// TodayView+DateHeadline.swift
// The day Today shows, said plainly (2026-12-16). The Mac draws a
// title-sized headline above the attendance band; iPhone and iPad carry the
// date in the navigation title and add a one-line "Not today" row with Back
// to Today when another day is showing. The words are `TodayDayHeading`'s.

import SwiftUI

extension TodayView {

    /// The shown day against the real today and the current school day.
    /// Reads `realDay` and `todayAnchor`, which `handleDayChange` moves at
    /// midnight and on return to the app, so a window left open overnight
    /// stops saying Tomorrow about the day that has come.
    var dayHeading: TodayDayHeading {
        TodayDayHeading(
            date: viewModel.date,
            now: realDay,
            currentSchoolDay: todayAnchor ?? nearestSchoolDaySync(to: realDay)
        )
    }

    /// Back to the current school day: the toolbar's Today and the headline's
    /// Back to Today.
    func goToCurrentSchoolDay() {
        let currentSchoolDay = nearestSchoolDaySync(to: Date())
        viewModel.date = AppCalendar.startOfDay(currentSchoolDay)
    }

    /// "Not today", in a small accent-tinted capsule.
    var notTodayPill: some View {
        Text("Not today")
            .font(AppTheme.ScaledFont.captionSemibold)
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .capsuleFill(Color.accentColor.opacity(0.15))
            .fixedSize()
            .accessibilityHidden(true) // the headline's label says it
    }

    var backToTodayButton: some View {
        Button {
            goToCurrentSchoolDay()
        } label: {
            Label("Back to Today", systemImage: "arrow.uturn.backward")
        }
        .buttonStyle(.bordered)
        .tint(.accentColor)
        .controlSize(.small)
        .fixedSize()
        .help("Return to the current school day")
    }

    #if os(macOS)
    /// "Today · Wednesday, December 16" in the primary color; another day in
    /// the accent color, with Not today and Back to Today beside it.
    var dateHeadline: some View {
        let heading = dayHeading
        return HStack(alignment: .center, spacing: 10) {
            Text(heading.title)
                .font(AppTheme.ScaledFont.titleLarge)
                .foregroundStyle(heading.showsNotToday ? Color.accentColor : Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityLabel(heading.accessibilityLabel)
                .accessibilityAddTraits(.isHeader)
            if heading.showsNotTodayPill { notTodayPill }
            if heading.showsNotToday { backToTodayButton }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .padding(.top, 12)
    }
    #endif

    #if os(iOS)
    /// One line at the top of the list, only while another day is showing:
    /// "Tomorrow" (or "Mon, Dec 21" with Not today) and Back to Today.
    @ViewBuilder
    var notTodayListSection: some View {
        let heading = dayHeading
        if heading.showsNotToday {
            Section {
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Text(heading.relativeWord ?? heading.shortDateText)
                            .font(AppTheme.ScaledFont.titleSmall)
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(1)
                        if heading.showsNotTodayPill { notTodayPill }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(heading.accessibilityLabel)
                    Spacer(minLength: 0)
                    backToTodayButton
                }
            }
        }
    }
    #endif
}
