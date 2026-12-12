import SwiftUI
import CoreData

struct WorkStepRow: View {
    @Environment(\.managedObjectContext) private var modelContext
    @Environment(SaveCoordinator.self) private var saveCoordinator
    @ObservedObject var step: CDWorkStep
    var onEdit: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            // Completion toggle
            Button {
                toggleCompletion()
            } label: {
                Image(systemName: step.iconName)
                    .foregroundStyle(step.statusColor)
                    .font(.scaled(.title3, mac: 20))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(step.isCompleted ? "Mark step not done" : "Mark step done")
            .help(step.isCompleted ? "Mark step not done" : "Mark step done")

            // Step number
            Text("\(step.orderIndex + 1).")
                .font(AppTheme.ScaledFont.captionSemibold)
                .foregroundStyle(.secondary)
                .frame(width: 24, alignment: .trailing)

            // Step content
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(step.title.isEmpty ? "Untitled Step" : step.title)
                        .font(AppTheme.ScaledFont.bodySemibold)
                        .strikethrough(step.isCompleted)
                        .foregroundStyle(step.isCompleted ? .secondary : .primary)

                    // Completion outcome badge
                    if step.isCompleted, let outcome = step.completionOutcome {
                        HStack(spacing: 3) {
                            Image(systemName: outcome.iconName)
                                .font(.caption2)
                            Text(outcome.displayName)
                                .font(AppTheme.ScaledFont.captionSemibold)
                        }
                        .foregroundStyle(outcome.color)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .capsuleFill(outcome.color.opacity(UIConstants.OpacityConstants.medium))
                    }
                }

                if !step.instructions.isEmpty {
                    Text(step.instructions)
                        .font(AppTheme.ScaledFont.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer()

            // Edit indicator
            Image(systemName: "chevron.right")
                .font(.scaled(.caption, mac: 12, weight: .semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(10)
        .background(Color.primary.opacity(UIConstants.OpacityConstants.trace))
        .cornerRadius(10)
        .contentShape(Rectangle())
        .onTapGesture { onEdit() }
    }

    /// Saved at once, like any other tick: it used to wait for some other
    /// screen's save. A failed save puts the tick back and says so.
    private func toggleCompletion() {
        let service = CDWorkStepServiceImpl(context: modelContext)
        let saved = saveCoordinator.saveEdit(in: modelContext, reason: "Toggle work step") {
            try service.toggleCompletion(step)
        }
        if !saved {
            ToastService.shared.showError("Couldn't save that step. Try again.")
        }
    }
}
