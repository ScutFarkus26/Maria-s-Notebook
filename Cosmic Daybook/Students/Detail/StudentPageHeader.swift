// StudentPageHeader.swift
// The one header of a child's page (students essentials 2026-12-03, item 14):
// her avatar, full name and a line saying where she is ("Upper Elementary ·
// 2nd year · age 10 · Here today"), with the three things done most from
// here (students pills, 2026-12-12): + Note, Lesson (a click gives a lesson,
// its arrow plans one for a day), Meeting (start one now, or book a day), "…"
// for Edit and Documents, and ✕ where the page slides out beside the pills.
// Each action once. The page had two headers (a name with "Student profile"
// above the tabs, and a gradient avatar with a level badge in Overview).

import SwiftUI

struct StudentPageHeader: View {
    let student: CDStudent
    /// Today's mark (`StudentOverviewSummary.todayStatus`).
    let todayStatus: AttendanceStatus?
    let onLogObservation: () -> Void
    /// Nil for a child who has left: no new lessons.
    let onGiveLesson: (() -> Void)?
    /// Give a lesson's sheet set to plan it for a day.
    let onPlanLesson: () -> Void
    let onEdit: () -> Void
    let onStartMeeting: () -> Void
    let onOpenDocuments: () -> Void
    /// Closes the page where it slides out beside the pills; nil elsewhere.
    var onClose: (() -> Void)?

    /// "Upper Elementary · 2nd year · age 10 · Here today".
    static func detailLine(
        for student: CDStudent, todayStatus: AttendanceStatus?, today: Date = Date(),
        calendar: Calendar = AppCalendar.shared
    ) -> String {
        var parts = [student.levelAndYearLong(on: today, calendar: calendar)]
        if let birthday = student.birthday {
            parts.append("age \(AgeUtils.wholeYears(birthday: birthday, today: today, calendar: calendar))")
        }
        if student.isEnrolled, let status = todayStatus.flatMap(StudentOverviewWords.today) {
            parts.append(status)
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        // Name and buttons on one row where they fit; on a phone the buttons
        // go under the name, and on the narrowest show their icons.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 16) {
                identity
                Spacer(minLength: 12)
                actions
            }
            VStack(alignment: .leading, spacing: 12) {
                identity
                actions
            }
            VStack(alignment: .leading, spacing: 12) {
                identity
                actions.labelStyle(.iconOnly)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
    }

    private var identity: some View {
        HStack(spacing: 14) {
            StudentAvatarView(student: student, size: 52)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(student.fullName)
                    .font(AppTheme.ScaledFont.titleLarge)
                    .lineLimit(1)
                Text(Self.detailLine(for: student, todayStatus: todayStatus))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Lesson as a split button: a click gives a lesson, the arrow plans one
    /// for a day. On the Mac a pull-down with a primary action; iOS opens such
    /// a menu only on a long press, so there the arrow is its own small menu.
    @ViewBuilder
    private func lessonButton(_ giveLesson: @escaping () -> Void) -> some View {
        #if os(macOS)
        Menu {
            planMenuItem
        } label: {
            Label("Lesson", systemImage: "book")
        } primaryAction: {
            giveLesson()
        }
        .menuIndicator(.visible)
        .fixedSize()
        .help("Give her a lesson; the arrow plans one for a day")
        #else
        HStack(spacing: 2) {
            Button(action: giveLesson) {
                Label("Lesson", systemImage: "book")
            }
            Menu {
                planMenuItem
            } label: {
                Image(systemName: "chevron.down")
                    .imageScale(.small)
            }
            .menuIndicator(.hidden)
            .accessibilityLabel("More lesson choices")
        }
        #endif
    }

    private var planMenuItem: some View {
        Button("Plan a lesson for a day…", systemImage: "calendar.badge.plus", action: onPlanLesson)
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Button(action: onLogObservation) {
                Label("Note", systemImage: "plus")
            }
            .help("Add a note about her")
            if let onGiveLesson {
                lessonButton(onGiveLesson)
            }
            if student.isEnrolled {
                StudentMeetingButton(student: student, onStartNow: onStartMeeting)
            }
            Menu {
                Button("Edit", systemImage: "pencil", action: onEdit)
                Button("Documents", systemImage: "folder", action: onOpenDocuments)
            } label: {
                Label("More", systemImage: "ellipsis")
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
            .labelStyle(.iconOnly)
            .accessibilityLabel("More actions")
            if let onClose {
                Button(action: onClose) {
                    Label("Close", systemImage: "xmark")
                }
                .labelStyle(.iconOnly)
                .help("Close her page (Esc)")
            }
        }
        .buttonStyle(.bordered)
        .fixedSize()
    }
}
