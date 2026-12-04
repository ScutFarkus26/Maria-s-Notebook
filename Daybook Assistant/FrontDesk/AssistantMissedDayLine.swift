import SwiftUI

/// "Yesterday's attendance never reached ParentLocker." with a Send for that
/// day, above today's ParentLocker line, the morning after a new day dropped
/// a send this phone still owed (`ParentLockerNudge`, Assistant audit
/// 2026-12-04, item 1). Send is the Send Now for another day, which asks
/// first; what it came to when it didn't go shows under it. The xmark puts
/// the line away without sending.
struct AssistantMissedDayLine: View {
    let day: Date
    let hadSend: Bool
    /// What the day's Send came to, when it didn't go.
    let message: String?
    let isSending: Bool
    let onSend: () -> Void
    let onDismiss: () -> Void
    /// An SE: the line, a small Send and the xmark on one row, so the grid
    /// keeps its last row.
    @Environment(\.assistantShortScreen) private var shortScreen

    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: shortScreen ? .center : .firstTextBaseline, spacing: 8) {
                Label(
                    ParentLockerNudge.missedLine(day: day, hadSend: hadSend, today: Date()),
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.footnote.weight(.medium))
                .foregroundStyle(.orange)
                .lineLimit(shortScreen ? 2 : nil)
                .frame(maxWidth: .infinity, alignment: .leading)
                if shortScreen {
                    sendButton.controlSize(.small)
                }
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(.secondary)
                .accessibilityLabel("Hide")
                .accessibilityHint("Hides this line without sending")
            }
            if !shortScreen {
                sendButton
            }
            if let message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            }
        }
        .transition(.opacity)
    }

    private var sendButton: some View {
        Button(action: onSend) {
            Label(ParentLockerNudge.sendTitle(day: day, today: Date()), systemImage: "paperplane")
                .font(.subheadline.weight(.semibold))
                .frame(
                    maxWidth: shortScreen ? nil : .infinity,
                    minHeight: shortScreen ? nil : AssistantPrimaryButton.labelHeightInBorderedButton
                )
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .disabled(isSending)
        .accessibilityHint("Asks first, then sends that day's attendance to ParentLocker")
    }
}
