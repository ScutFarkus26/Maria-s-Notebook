// ClassGridShared.swift
// The marks' short key the child's own Three-Year View shows. (Three Years'
// angled names and key went with the class Three Years view, 2026-12-04.)

import SwiftUI

/// The marks' key in one short line, for the child's own Three-Year View on her page:
/// the five rungs it draws and the recall ring.
struct ClassGridMarksLegend: View {
    /// The five rungs the map draws, lowest first.
    static let states: [ChecklistDisplayStatus] = [.notReady, .presented, .practicing, .reviewing, .mastered]

    static func title(_ state: ChecklistDisplayStatus) -> String {
        state == .notReady ? "Not yet" : state.label
    }

    var body: some View {
        HStack(spacing: 14) {
            ForEach(Self.states, id: \.self) { status in
                HStack(spacing: 4) {
                    ChecklistMark(status: status, size: 10)
                    Text(Self.title(status))
                }
            }
            HStack(spacing: 4) {
                ChecklistMark(status: .mastered, recall: .shaky, size: 10)
                    .padding(.horizontal, 2)
                Text("Recall ring")
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "Key: dot not yet, quarter filled presented, half practicing, three quarters reviewing, "
                + "green with a check mastered; a ring is the latest recall check"
        )
    }
}
