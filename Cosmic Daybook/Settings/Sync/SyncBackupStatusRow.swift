import SwiftUI

/// The status line at the top of Sync and backup (`SyncBackupStatus`): a
/// small dot (or a spinner while something runs), one bold line, one grey
/// line, a bar while a backup or restore runs, and at most one fix.
struct SyncBackupStatusRow: View {
    let status: SyncBackupStatus
    var onAction: (SyncBackupStatus.Action) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                indicator
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.title)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                    Text(status.detail)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                #if os(macOS)
                actionButton
                #endif
            }
            .accessibilityElement(children: .combine)

            if let progress = status.progress {
                ProgressView(value: progress)
                    .accessibilityHidden(true)
            }
        }
        #if os(iOS)
        // A full-width text button on its own row reads as the fix on a phone.
        if status.action != nil {
            actionButton
        }
        #endif
    }

    @ViewBuilder
    private var indicator: some View {
        if status.tone == .busy {
            ProgressView()
                .controlSize(.small)
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
        } else {
            Circle()
                .fill(dotColor)
                .frame(width: 9, height: 9)
                .accessibilityHidden(true)
        }
    }

    private var dotColor: Color {
        switch status.tone {
        case .good: return .green
        case .warning: return .orange
        case .problem: return .red
        case .neutral, .busy: return .gray
        }
    }

    @ViewBuilder
    private var actionButton: some View {
        if let action = status.action, let title = status.actionTitle {
            Button(title) { onAction(action) }
        }
    }
}

// The `#Preview` closure is expanded and type-checked in every compiler job
// for the module; a private view is checked once, in this file's job.
private struct SyncBackupStatusRowPreview: View {
    var body: some View {
        Form {
            Section {
                SyncBackupStatusRow(status: SyncBackupStatus.make(.init(lastSync: .now, lastBackup: .now)))
            }
            Section {
                SyncBackupStatusRow(status: SyncBackupStatus.make(.init(syncStopped: true)))
            }
            Section {
                SyncBackupStatusRow(status: SyncBackupStatus.make(.init(backupProgress: 0.42)))
            }
        }
        .formStyle(.grouped)
    }
}

#Preview {
    SyncBackupStatusRowPreview()
}
