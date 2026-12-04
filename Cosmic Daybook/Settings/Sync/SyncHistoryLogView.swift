import SwiftUI

// MARK: - Sync History Log View

/// Displays a chronological log of recent sync events.
struct SyncHistoryLogView: View {
    let logger: SyncEventLogger
    @State private var showingClearConfirmation = false

    @Environment(\.dependencies) private var dependencies

    private var problemCount: Int { logger.events.filter { $0.status == "error" }.count }

    var body: some View {
        Form {
            // What the cut Sync problems page told: what's waiting and what last went wrong.
            Section {
                LabeledContent("Changes waiting to send") {
                    Text(dependencies.cloudKitSyncStatusService.pendingLocalChanges, format: .number)
                        .monospacedDigit()
                }
                LabeledContent("Problems in this list") {
                    Text(problemCount, format: .number)
                        .monospacedDigit()
                }
                if let error = dependencies.cloudKitSyncStatusService.lastSyncError {
                    // A sentence, so it reads under its label rather than squeezed beside it.
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Last problem")
                        Text(error)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } footer: {
                Text("When the same thing is changed on two devices, the most recent change wins.")
            }

            Section {
                if logger.events.isEmpty {
                    Text("Each time iCloud, Calendar or Reminders syncs, it shows up here.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(logger.events) { event in
                        eventRow(event)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Sync history")
        .inlineNavigationTitle()
        .toolbar {
            if !logger.events.isEmpty {
                ToolbarItem(placement: .destructiveAction) {
                    Button("Clear", role: .destructive) {
                        showingClearConfirmation = true
                    }
                }
            }
        }
        .confirmationDialog(
            "Clear sync history?",
            isPresented: $showingClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear History", role: .destructive) {
                logger.clearHistory()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This empties the list of recent sync activity on this device. Your notebook isn't changed.")
        }
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "success": return AppColors.success
        case "error": return AppColors.destructive
        case "started": return AppColors.info
        default: return .secondary
        }
    }

    /// The name for a logged sync type ("cloudkit" reads as "iCloud").
    private func typeName(_ type: String) -> String {
        switch type {
        case "cloudkit": return "iCloud"
        case "calendar": return "Calendar"
        case "reminders": return "Reminders"
        default: return type.capitalized
        }
    }

    /// One event: a dot that's red for a problem, what happened, which sync and when.
    private func eventRow(_ event: SyncEventLogger.SyncEvent) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle()
                .fill(statusColor(event.status))
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.shownMessage)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(event.status == "error" ? "Problem: \(event.shownMessage)" : event.shownMessage)
                Text(eventSubtitle(event))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                if let detail = event.shownDetail {
                    TechnicalDetailsDisclosure(details: detail)
                }
            }
        }
    }

    /// "iCloud · 5 minutes ago · 3 times".
    private func eventSubtitle(_ event: SyncEventLogger.SyncEvent) -> String {
        var parts = [typeName(event.type), event.timestamp.formatted(.relative(presentation: .named))]
        if event.count > 1 { parts.append("\(event.count) times") }
        return parts.joined(separator: " · ")
    }
}
