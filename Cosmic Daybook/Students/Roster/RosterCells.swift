// RosterCells.swift
// The pieces the roster is drawn from, on every platform: the Mac table's
// cells, the iPhone and iPad rows, the level filter and the footer. Each cell
// carries its own VoiceOver label, which says "overdue" where the cell shows
// the warning symbol.

import SwiftUI

/// The roster's colors. Overdue is a darker orange than the system's, so it
/// reads as text on white; every tinted value also has its word or symbol.
enum RosterStyle {
    static let overdue = Color(
        light: Color(red: 0.70, green: 0.32, blue: 0.0),
        dark: Color(red: 1.0, green: 0.62, blue: 0.26)
    )
    static let here = Color(
        light: Color(red: 0.10, green: 0.50, blue: 0.22),
        dark: Color(red: 0.40, green: 0.84, blue: 0.50)
    )
    static let absent = Color(
        light: Color(red: 0.75, green: 0.13, blue: 0.13),
        dark: Color(red: 1.0, green: 0.45, blue: 0.42)
    )

    static func color(_ tone: RosterSignalText.Tone) -> Color {
        switch tone {
        case .here: return here
        case .late: return AppColors.attention
        case .absent: return absent
        case .neutral: return .secondary
        }
    }
}

/// The warning symbol beside an overdue value.
struct RosterOverdueMark: View {
    var body: some View {
        Image(systemName: "exclamationmark.triangle.fill")
            .font(AppTheme.ScaledFont.captionSemibold)
            .foregroundStyle(RosterStyle.overdue)
            .accessibilityHidden(true)
    }
}

// MARK: - Cells

/// The child: avatar, name, and "Upper · 2nd year" under it.
struct RosterChildCell: View {
    let student: CDStudent
    var avatarSize: CGFloat = 30
    /// "Birthday Tue", "Hebrew birthday Wed", shown beside the name in a birthday week.
    var birthdays: [String] = []

    var body: some View {
        HStack(spacing: 10) {
            StudentAvatarView(student: student, size: avatarSize)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(student.fullName)
                        .font(AppTheme.ScaledFont.bodySemibold)
                        .lineLimit(1)
                    ForEach(birthdays, id: \.self) { birthday in
                        RosterTag(text: birthday, tint: .orange)
                    }
                }
                Text(student.levelAndYearShort())
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            ([student.fullName, student.levelAndYearShort()] + birthdays).joined(separator: ", ")
        )
    }
}

/// Today: "Here", "Absent", "Late 9:20", tinted but always in words.
struct RosterTodayCell: View {
    let presence: StudentSignals.Presence

    var body: some View {
        let tone = RosterSignalText.tone(presence)
        Text(RosterSignalText.today(presence))
            .font(tone == .neutral ? AppTheme.ScaledFont.body : AppTheme.ScaledFont.bodySemibold)
            .foregroundStyle(RosterStyle.color(tone))
            .lineLimit(1)
            .accessibilityLabel(RosterSignalText.todaySpoken(presence))
    }
}

/// A lesson on two lines: its name, and "Area · when" under it.
struct RosterLessonCell: View {
    let title: String
    let detail: String?
    var overdue = false
    var isPlaceholder = false
    let spoken: String

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                if overdue { RosterOverdueMark() }
                Text(title)
                    .font(overdue ? AppTheme.ScaledFont.bodySemibold : AppTheme.ScaledFont.body)
                    .foregroundStyle(overdue ? RosterStyle.overdue : isPlaceholder ? .secondary : .primary)
                    .lineLimit(1)
            }
            if let detail {
                Text(detail)
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(overdue ? RosterStyle.overdue : .secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }
}

extension RosterLessonCell {
    /// The Last lesson column: "Clauses", "Language · 7 days ago".
    static func lastLesson(_ signals: StudentSignals, now: Date, calendar: Calendar) -> RosterLessonCell {
        RosterLessonCell(
            title: RosterSignalText.lastLessonTitle(signals.lastLesson),
            detail: RosterSignalText.lastLessonDetail(signals.lastLesson, now: now, calendar: calendar),
            overdue: signals.isLessonOverdue,
            spoken: RosterSignalText.lastLessonSpoken(
                signals.lastLesson, overdue: signals.isLessonOverdue, now: now, calendar: calendar
            )
        )
    }

    /// The Up next column: "Bead chains", "Math · Thu", or "—".
    static func upNext(_ signals: StudentSignals, now: Date, calendar: Calendar) -> RosterLessonCell {
        RosterLessonCell(
            title: signals.nextLesson?.lessonName ?? "—",
            detail: RosterSignalText.upNextDetail(signals.nextLesson, now: now, calendar: calendar),
            isPlaceholder: signals.nextLesson == nil,
            spoken: RosterSignalText.upNextSpoken(signals.nextLesson, now: now, calendar: calendar)
        )
    }
}

/// Observed: "6 days ago", with the warning when it has been 3 weeks or more.
struct RosterObservedCell: View {
    let lastObserved: Date?
    let overdue: Bool
    let now: Date
    let calendar: Calendar

    var body: some View {
        HStack(spacing: 4) {
            if overdue { RosterOverdueMark() }
            Text(RosterSignalText.observed(lastObserved, now: now, calendar: calendar))
                .font(overdue ? AppTheme.ScaledFont.bodySemibold : AppTheme.ScaledFont.body)
                .foregroundStyle(overdue ? RosterStyle.overdue : .primary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            RosterSignalText.observedSpoken(lastObserved, overdue: overdue, now: now, calendar: calendar)
        )
    }
}

/// Met: "8 school days ago", with the warning when she is past her meeting
/// rhythm (`MeetingRhythm`); "Off" when meetings are off for her.
struct RosterMetCell: View {
    let status: MeetingRhythmStatus?

    var body: some View {
        if let status {
            HStack(spacing: 4) {
                if status.isDue { RosterOverdueMark() }
                Text(MeetingRhythmText.cell(status))
                    .font(status.isDue ? AppTheme.ScaledFont.bodySemibold : AppTheme.ScaledFont.body)
                    .foregroundStyle(
                        status.isDue ? RosterStyle.overdue : (status.rhythmDays == nil ? .secondary : .primary)
                    )
                    .lineLimit(1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(MeetingRhythmText.spoken(status))
        } else {
            Text("\u{2014}").foregroundStyle(.secondary).accessibilityLabel("No meeting rhythm")
        }
    }
}

/// Work: "2 open", or "—".
struct RosterWorkCell: View {
    let openCount: Int

    var body: some View {
        Text(RosterSignalText.work(openCount))
            .font(AppTheme.ScaledFont.body)
            .foregroundStyle(openCount > 0 ? .primary : .secondary)
            .lineLimit(1)
            .accessibilityLabel(RosterSignalText.workSpoken(openCount))
    }
}

// MARK: - Level filter

/// "All 24 / Upper 18 / Adolescent 6", the counts live. A Lower child shows
/// under All only.
struct RosterLevelPicker: View {
    @Binding var selection: StudentsFilter
    let counts: RosterCounts

    var body: some View {
        Picker("Level", selection: $selection) {
            ForEach(StudentsFilter.allCases, id: \.self) { filter in
                Text("\(filter.title) \(counts.count(for: filter))")
                    .accessibilityLabel("\(filter.title), \(counts.count(for: filter)) students")
                    .tag(filter)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}

// MARK: - Footer

/// Under the roster: what the warning means, and the way to former students.
struct RosterFooter: View {
    let formerCount: Int
    /// "Click a child to open." on the Mac; nil where the list says it itself.
    var hint: String?
    let onShowFormer: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                RosterOverdueMark()
                Text(RosterSignalText.overdueLegend)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Warning sign \(RosterSignalText.overdueLegend)")
            if let hint {
                Text(hint)
            }
            if formerCount > 0 {
                Button(action: onShowFormer) {
                    Text(RosterSignalText.formerLink(formerCount))
                        .font(AppTheme.ScaledFont.captionSemibold)
                        .foregroundStyle(.tint)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
        }
        .font(AppTheme.ScaledFont.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
