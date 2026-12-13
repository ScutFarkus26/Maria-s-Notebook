// ToastService.swift
// Centralized toast/notification management for the app

import SwiftUI
import OSLog

/// Toast message types for different visual styles
enum ToastType {
    case success
    case info
    case warning
    case error

    var backgroundColor: Color {
        switch self {
        case .success: return Color.green.opacity(UIConstants.OpacityConstants.almostOpaque)
        case .info: return Color.black.opacity(UIConstants.OpacityConstants.nearSolid)
        case .warning: return Color.orange.opacity(UIConstants.OpacityConstants.almostOpaque)
        case .error: return Color.red.opacity(UIConstants.OpacityConstants.almostOpaque)
        }
    }

    var iconName: String? {
        switch self {
        case .success: return "checkmark.circle.fill"
        case .info: return nil
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.circle.fill"
        }
    }
}

/// A labeled action button for a toast (e.g. "Retry", "Open Settings")
struct ToastAction {
    let label: String
    let handler: () -> Void
}

/// A toast message to display
struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let message: String
    let type: ToastType
    let duration: TimeInterval
    let undoAction: (() -> Void)?
    let action: ToastAction?

    init(
        _ message: String,
        type: ToastType = .info,
        duration: TimeInterval = 2.0,
        undoAction: (() -> Void)? = nil,
        action: ToastAction? = nil
    ) {
        self.message = message
        self.type = type
        self.duration = duration
        self.undoAction = undoAction
        self.action = action
    }

    static func == (lhs: ToastMessage, rhs: ToastMessage) -> Bool {
        lhs.id == rhs.id
    }
}

/// Centralized toast service for displaying transient notifications
@Observable
final class ToastService {
    private static let logger = Logger.ui

    /// Shared instance for app-wide toast display
    static let shared = ToastService()

    /// The current toast message to display (nil when no toast is shown)
    private(set) var currentToast: ToastMessage?

    /// Queue of pending toasts
    private var toastQueue: [ToastMessage] = []

    /// Timer for auto-dismissing toasts
    private var dismissTask: Task<Void, Never>?

    /// True between one toast leaving and the next queued one showing. A toast
    /// shown in that gap would be pushed out by the queued one a moment later,
    /// so new toasts wait in the queue until the hand-off is done.
    private(set) var isHandingOff = false

    /// The pause between one toast leaving and the next one showing.
    private let handOffDelay: Duration

    /// The app uses `shared`; tests make their own with a short hand-off.
    init(handOffDelay: Duration = .milliseconds(200)) {
        self.handOffDelay = handOffDelay
    }

    /// The toasts waiting their turn, oldest first.
    var queuedToasts: [ToastMessage] { toastQueue }

    /// Show a toast message
    /// - Parameters:
    ///   - message: The message to display
    ///   - type: The type of toast (affects styling)
    ///   - duration: How long to show the toast (default 2 seconds)
    ///   - undoAction: Optional closure to execute if user taps Undo
    ///   - action: Optional second button (e.g. "Details…")
    func show(
        _ message: String, type: ToastType = .info,
        duration: TimeInterval = 2.0,
        undoAction: (() -> Void)? = nil,
        action: ToastAction? = nil
    ) {
        let effectiveDuration = undoAction != nil || action != nil
            ? max(duration, 4.0) : duration
        let toast = ToastMessage(
            message, type: type,
            duration: effectiveDuration,
            undoAction: undoAction,
            action: action
        )
        enqueue(toast)
    }

    /// Enqueue a fully-constructed toast message
    private func enqueue(_ toast: ToastMessage) {
        // Trigger haptic feedback based on toast type
        switch toast.type {
        case .success: HapticService.shared.notification(.success)
        case .warning: HapticService.shared.notification(.warning)
        case .error:
            HapticService.shared.notification(.error)
            // Every error message the app shows is kept for Claude (`ProblemLog`).
            ProblemReport.record("app", toast.message)
        case .info: break
        }

        // If no toast is showing and none is about to, show immediately
        if currentToast == nil && !isHandingOff {
            showToast(toast)
        } else {
            // Queue the toast
            toastQueue.append(toast)
        }
    }

    /// Show a success toast
    func showSuccess(_ message: String, duration: TimeInterval = 2.0) {
        show(message, type: .success, duration: duration)
    }

    /// Show an info toast
    func showInfo(_ message: String, duration: TimeInterval = 2.0) {
        show(message, type: .info, duration: duration)
    }

    /// Show an error toast (for non-critical errors that don't need an alert)
    func showError(_ message: String, duration: TimeInterval = 3.0) {
        show(message, type: .error, duration: duration)
    }

    /// Show an error toast with an action button (e.g. "Retry")
    func showError(_ message: String, actionLabel: String, action: @escaping () -> Void) {
        let toast = ToastMessage(
            message, type: .error, duration: 5.0,
            action: ToastAction(label: actionLabel, handler: action)
        )
        enqueue(toast)
    }

    /// Dismiss the current toast immediately
    func dismiss() {
        // A second dismiss (a tap as the timer fires) must not start a second
        // hand-off, which would show one queued toast and push it straight out.
        guard currentToast != nil else { return }
        dismissTask?.cancel()
        adaptiveWithAnimation(.easeInOut(duration: 0.25)) {
            currentToast = nil
        }
        showNextToast()
    }

    // MARK: - Private

    private func showToast(_ toast: ToastMessage) {
        dismissTask?.cancel()

        adaptiveWithAnimation(.spring(response: 0.35, dampingFraction: 0.9)) {
            currentToast = toast
        }

        // Schedule auto-dismiss
        dismissTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(toast.duration))
                guard !Task.isCancelled else { return }
                self?.dismiss()
            } catch {
                Self.logger.warning("Task sleep interrupted: \(error, privacy: .public)")
            }
        }
    }

    private func showNextToast() {
        guard !toastQueue.isEmpty, !isHandingOff else { return }
        isHandingOff = true

        // Small delay before showing next toast
        Task { [weak self, handOffDelay] in
            try? await Task.sleep(for: handOffDelay)
            guard let self else { return }
            self.isHandingOff = false
            guard self.currentToast == nil, !self.toastQueue.isEmpty else { return }
            self.showToast(self.toastQueue.removeFirst())
        }
    }
}

// MARK: - Toast View

/// A view that displays the current toast message
struct ToastOverlay: View {
    let toastService: ToastService

    var body: some View {
        Group {
            if let toast = toastService.currentToast {
                ToastView(toast: toast) {
                    toastService.dismiss()
                }
                .onTapGesture {
                    toastService.dismiss()
                }
            }
        }
    }
}

/// The actual toast view component
struct ToastView: View {
    let toast: ToastMessage
    var onUndo: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            if let iconName = toast.type.iconName {
                Image(systemName: iconName)
                    .font(AppTheme.ScaledFont.bodySemibold)
            }

            Text(toast.message)
                .font(AppTheme.ScaledFont.captionSemibold)

            if let undoAction = toast.undoAction {
                Button {
                    undoAction()
                    onUndo?()
                } label: {
                    Text("Undo")
                        .font(AppTheme.ScaledFont.captionSemibold)
                        .underline()
                }
                .buttonStyle(.plain)
            }

            if let action = toast.action {
                Button {
                    action.handler()
                    onUndo?()
                } label: {
                    Text(action.label)
                        .font(AppTheme.ScaledFont.captionSemibold)
                        .underline()
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .surface(UIConstants.CornerRadius.control, fill: toast.type.backgroundColor, style: .continuous)
        .foregroundStyle(.white)
        .shadow(color: Color.black.opacity(UIConstants.OpacityConstants.moderate), radius: 6, x: 0, y: 3)
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}
