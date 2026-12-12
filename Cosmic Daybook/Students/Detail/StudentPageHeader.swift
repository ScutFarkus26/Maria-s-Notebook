// StudentPageHeader.swift
// The one header of a child's page (students essentials 2026-12-03, item 14):
// her avatar, full name and a line saying where she is ("Upper Elementary ·
// 2nd year · age 10 · Here today"), with the three things done most from
// here: Log observation, Give a lesson, Edit. Start Meeting and Documents sit
// in the "…" menu. The page had two headers (a name with "Student profile"
// above the tabs, and a gradient avatar with a level badge in Overview).

import SwiftUI

struct StudentPageHeader: View {
    let student: CDStudent
    /// Today's mark (`StudentOverviewSummary.todayStatus`).
    let todayStatus: AttendanceStatus?
    let onLogObservation: () -> Void
    /// Nil for a child who has left: no new lessons.
    let onGiveLesson: (() -> Void)?
    let onEdit: () -> Void
    let onStartMeeting: () -> Void
    let onOpenDocuments: () -> Void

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

    private var actions: some View {
        HStack(spacing: 8) {
            Button(action: onLogObservation) {
                Label("Add a note", systemImage: "square.and.pencil")
            }
            if let onGiveLesson {
                Button(action: onGiveLesson) {
                    Label("Give a lesson", systemImage: "book")
                }
            }
            if student.isEnrolled {
                StudentMeetingButton(student: student)
            }
            Button(action: onEdit) {
                Label("Edit", systemImage: "pencil")
            }
            .help("Edit name, nickname, birthday, level and enrollment")

            Menu {
                Button("Start Meeting", systemImage: "person.2", action: onStartMeeting)
                Button("Documents", systemImage: "folder", action: onOpenDocuments)
            } label: {
                Label("More", systemImage: "ellipsis")
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
            .labelStyle(.iconOnly)
            .accessibilityLabel("More actions")
        }
        .buttonStyle(.bordered)
        .fixedSize()
    }
}
