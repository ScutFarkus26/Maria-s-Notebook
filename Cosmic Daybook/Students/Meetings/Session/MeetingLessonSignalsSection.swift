// MeetingLessonSignalsSection.swift
// "From her lessons since <last meeting>" at the top of the meeting's
// context (plan "Giving a lesson", step 9): one line each for a Shaky or Not
// ready mark, a note from a lesson, and her Needed-first work.

import SwiftUI

struct MeetingLessonSignalsSection: View {
    let title: String
    let signals: MeetingLessonSignals

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            ForEach(signals.lines) { line in
                Label {
                    Text(line.text)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: icon(line.kind))
                        .foregroundStyle(color(line.kind))
                }
            }
        }
    }

    private func icon(_ kind: MeetingLessonSignalKind) -> String {
        switch kind {
        case .shaky: "waveform.path"
        case .notReady: "hand.raised"
        case .note: "note.text"
        case .work: "exclamationmark.circle"
        }
    }

    private func color(_ kind: MeetingLessonSignalKind) -> Color {
        switch kind {
        case .shaky, .work: .orange
        case .notReady: .red
        case .note: .secondary
        }
    }
}
