// TodayViewListRows.swift
// List row components for TodayView

import SwiftUI

// MARK: - Subtle Row Button Style

/// A row-wide button with a soft press. The whole label is clickable, blank
/// space included: a custom style hit-tests only what it draws, so on the Mac
/// a click beside a to-do's title or between its lines did nothing
/// (2026-12-15).
struct SubtleRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1.0)
            .adaptiveAnimation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == SubtleRowButtonStyle {
    static var subtleRow: SubtleRowButtonStyle { SubtleRowButtonStyle() }
}

// MARK: - List Row Components

// `LessonListRow` lives in TodayLessonListRow.swift, beside its student chips.

struct ScheduledWorkListRow: View {
    let item: ScheduledWorkItem
    let studentName: String
    let lessonName: String
    var onTap: () -> Void

    private var accessibilityLabelText: String {
        let reasonLabel = CheckInReason.displayName(forStoredPurpose: item.checkIn.purpose)
        var label = "\(reasonLabel) for \(studentName), \(lessonName)"
        label += ", scheduled for \(DateFormatters.mediumDate.string(from: item.checkIn.date ?? Date()))"
        if !item.checkIn.latestUnifiedNoteText.isEmpty {
            label += ", note: \(item.checkIn.latestUnifiedNoteText)"
        }
        return label
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(studentName)
                        .font(AppTheme.ScaledFont.callout)
                        .foregroundStyle(.primary)
                    Text(lessonName)
                        .font(AppTheme.ScaledFont.caption)
                        .foregroundStyle(.tertiary)

                    if !item.checkIn.latestUnifiedNoteText.isEmpty {
                        Text(item.checkIn.latestUnifiedNoteText)
                            .font(AppTheme.ScaledFont.caption)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Text(item.checkIn.date ?? Date(), style: .date)
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.subtleRow)
        .accessibilityLabel(accessibilityLabelText)
        .accessibilityHint("Views work details")
    }
}

// `FollowUpWorkListRow` lives in TodayGoneQuietRows.swift, with Gone quiet's other pieces.

struct CompletionListRow: View {
    let studentName: String
    let lessonName: String
    let work: CDWorkModel

    private var hasNotes: Bool {
        !work.latestUnifiedNoteText.isEmpty
    }

    private var accessibilityLabelText: String {
        var label = "Completed: \(lessonName) by \(studentName)"
        if hasNotes {
            label += ", has notes"
        }
        return label
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(studentName)
                    .font(AppTheme.ScaledFont.callout)
                    .foregroundStyle(.tertiary)
                Text(lessonName)
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.quaternary)
            }
            Spacer()
            if hasNotes {
                Image(systemName: SFSymbol.Text.textAlignLeft)
                    .font(.caption)
                    .foregroundStyle(.quaternary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabelText)
        .accessibilityHint("Views completion details")
    }
}

struct ScheduledMeetingListRow: View {
    let studentName: String
    var showsLeadingIcon: Bool = true
    var onTap: (() -> Void)?

    @ViewBuilder
    private var rowContent: some View {
        HStack(spacing: 12) {
            if showsLeadingIcon {
                Image(systemName: "person.crop.circle.badge.clock")
                    .font(.scaled(.subheadline, mac: 14))
                    .foregroundStyle(.teal.opacity(UIConstants.OpacityConstants.heavy))
                    .frame(width: 20)
            }

            Text(studentName)
                .font(AppTheme.ScaledFont.callout)
                .foregroundStyle(.primary)

            Spacer()

            Text("Meeting")
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(.secondary)
        }
    }

    var body: some View {
        if let onTap {
            Button(action: onTap) {
                rowContent
            }
            .buttonStyle(.subtleRow)
            .accessibilityLabel("Meeting with \(studentName)")
            .accessibilityHint("Starts the meeting")
        } else {
            rowContent
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Meeting with \(studentName)")
                .accessibilityHint("Starts the meeting. Can be reordered")
        }
    }
}
