// TodayLessonListRow+Band.swift
// The line under a compact lesson row about its time (Danny's Today at
// 1:21 PM, 2026-12-16): "Time passed" with its moves, or "No room before
// clean-up" (`TodayViewLessonTimes.swift` decides which); and the row's
// VoiceOver label, which reads it.

import SwiftUI

/// A line under a compact lesson row about its time (Danny's Today at
/// 1:21 PM, 2026-12-16): "Time passed" on a lesson whose time has gone by,
/// "No room before clean-up" on one that won't fit, with the moves for it.
struct LessonRowBand {
    let text: String
    let systemImage: String
    /// Orange, as the meeting row's "Time passed"; else secondary.
    var warns = true
    /// The first is drawn bordered, the rest borderless.
    var buttons: [LessonRowAction] = []
}

extension LessonListRow {

    /// The row's VoiceOver label.
    var accessibilityLabelText: String {
        var label = "Lesson: \(lessonName)"
        if let startTime {
            label += ", " + LessonTimeText.spokenPhrase(startTime)
        } else if let half = upNext?.halfTag {
            switch half {
            case "PM": label += ", in the afternoon"
            case "AM": label += ", in the morning"
            default: label += ", " + half.replacingOccurrences(of: "~", with: "about ")
            }
        }
        if let band { label += ", " + band.text }
        if let subject = upNext?.subject { label += ", \(subject.title)" }
        if let position = upNext?.strandPosition { label += ", \(position)" }
        let here = children.filter { !$0.isAbsent }.map(\.name)
        let absent = children.filter(\.isAbsent).map(\.name)
        if !here.isEmpty {
            label += ", for \(here.joined(separator: ", "))"
        }
        if !absent.isEmpty {
            label += ", absent: \(absent.joined(separator: ", "))"
        }
        if isPresented {
            label += ", given"
        } else if let hereText {
            label += ", \(hereText)"
        }
        if form == .compact, hasSomethingToCheck {
            label += ", work to check first"
        }
        return label
    }

    /// "Time passed" or "No room before clean-up", and its moves.
    func bandLine(_ band: LessonRowBand) -> some View {
        FlowLayout(spacing: 8) {
            Label(band.text, systemImage: band.systemImage)
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(band.warns ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
            ForEach(Array(band.buttons.enumerated()), id: \.offset) { index, button in
                if index == 0 {
                    Button(button.title, action: button.action)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .fixedSize()
                } else {
                    Button(button.title, action: button.action)
                        .buttonStyle(.borderless)
                        .controlSize(.small)
                        .fixedSize()
                }
            }
        }
    }
}
