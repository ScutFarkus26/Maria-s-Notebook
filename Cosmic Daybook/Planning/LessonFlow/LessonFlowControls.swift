// LessonFlowControls.swift
// Start and Finish as every surface draws them (plan "Giving a lesson",
// step 2): Start before the lesson, "Started 9:22 · Undo" once begun, and
// Finish (⌘↩ where the surface says). 44 points tall on the iPhone and iPad.

import SwiftUI

/// Start, or "Started 9:22" with Undo once begun.
struct LessonFlowStartControls: View {
    let startedAt: Date?
    var compact = false
    let onStart: () -> Void
    let onUndo: () -> Void

    var body: some View {
        if let startedAt {
            HStack(spacing: 6) {
                Label(LessonFlowStarts.line(startedAt), systemImage: "play.circle.fill")
                    .font(AppTheme.ScaledFont.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Button("Undo", action: onUndo)
                    .buttonStyle(.borderless)
                    .frame(minHeight: 44)
                    .help("Takes the start back; the times after it go back too")
            }
        } else {
            Button(action: onStart) {
                Label("Start", systemImage: "play.fill")
                    .frame(minHeight: compact ? 32 : 36)
            }
            .buttonStyle(.bordered)
            .controlSize(compact ? .regular : .large)
            .frame(minHeight: 44)
            .help("Checks who is here and earlier work only when there's a question, then starts the lesson")
        }
    }
}

/// Finish: opens How did it go?
struct LessonFlowFinishButton: View {
    var isProminent = false
    var shortcut: KeyboardShortcut? = KeyboardShortcut(.return, modifiers: .command)
    let action: () -> Void

    var body: some View {
        let button = Button(action: action) {
            Text("Finish")
                .font(isProminent ? AppTheme.ScaledFont.bodySemibold : AppTheme.ScaledFont.callout)
                .padding(.horizontal, isProminent ? 18 : 6)
                .frame(minHeight: 32)
        }
        .controlSize(isProminent ? .large : .regular)
        .frame(minHeight: 44)
        .help("Records how the lesson went")
        Group {
            if isProminent {
                button.buttonStyle(.borderedProminent)
            } else {
                button.buttonStyle(.bordered)
            }
        }
        .keyboardShortcut(shortcut)
    }
}
