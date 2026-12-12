// ChecklistStrandPill.swift
// One child's cell on a strand's summary row (Whole class › Record, slim
// sidebar 2026-12-12): how many of the strand's lessons she has been given,
// a check when she has them all, the accent ring when it is her current Up
// next strand, and nothing when she hasn't started it.

import SwiftUI

struct ChecklistStrandPill: View {
    let given: Int
    let total: Int
    let isCurrent: Bool

    private var isDone: Bool { total > 0 && given >= total }

    var body: some View {
        Group {
            if isDone {
                Image(systemName: "checkmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 18)
                    .background(Color.green.opacity(0.85), in: .capsule)
            } else if given > 0 || isCurrent {
                Text("\(given)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .frame(width: 26, height: 18)
                    .background(Color.primary.opacity(0.07), in: .capsule)
            } else {
                Color.clear.frame(width: 26, height: 18)
            }
        }
        .overlay {
            if isCurrent {
                Capsule().strokeBorder(Color.accentColor, lineWidth: 1.5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        var text = isDone ? "All \(total) given" : given == 0 ? "Not started" : "\(given) of \(total) given"
        if isCurrent { text += ", her current strand" }
        return text
    }
}
