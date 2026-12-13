import Foundation
import SwiftUI
import CoreData
import OSLog

@Observable
final class SaveCoordinator {
    private static let logger = Logger.database

    var lastSaveError: Error?
    var lastSaveErrorMessage: String?
    var isShowingSaveError: Bool = false

    /// When true, suppress presenting UI alerts on save failures (used in previews)
    var suppressAlerts: Bool = false

    private let toastService: ToastService

    init(toastService: ToastService = ToastService.shared) {
        self.toastService = toastService
    }

    // Weak reference wrapper to safely hold NSManagedObjectContext references
    private class WeakContextHolder {
    }

    // Save batching to reduce database write contention
    private var pendingSaves: [ObjectIdentifier: WeakContextHolder] = [:]
    private var saveTimer: Timer?

    /// Perform a centralized save with consistent error handling.
    /// - Parameters:
    ///   - context: The `NSManagedObjectContext` to save.
    ///   - reason: Optional, short description of why the save is occurring. It goes to the log,
    ///     never to the screen: it's a developer label ("Toggle pin status").
    ///   - alertOnFailure: `false` when the caller shows its own plain message for a failed save,
    ///     so one failure doesn't raise two alerts. The error is still logged and kept in
    ///     `lastSaveError` / `lastSaveErrorMessage`.
    /// - Returns: `true` if the save succeeded; `false` if it failed (and, unless the caller
    ///   reports it, the global alert was raised).
    @discardableResult
    func save(_ context: NSManagedObjectContext, reason: String? = nil, alertOnFailure: Bool = true) -> Bool {
        // Avoid unnecessary writes if nothing changed
        if !context.hasChanges {
            return true
        }
        do {
            try context.save()
            return true
        } catch {
            // `.fault` survives release log capture, so a failed save is
            // visible even when the alert below is suppressed or dismissed.
            Self.logger.fault("Failed to save context (\(reason ?? "no reason")): \(error.localizedDescription)")
            self.lastSaveError = error
            self.lastSaveErrorMessage = AppErrorMessages.saveFailureMessage(for: error)
            let nsError = error as NSError
            ProblemReport.record(
                "save", AppErrorMessages.saveFailureMessage(for: error),
                detail: "\(reason ?? "Save"): \(nsError.localizedDescription) [\(nsError.domain) (\(nsError.code))]"
            )
            if alertOnFailure && !self.suppressAlerts && !self.isShowingSaveError {
                self.isShowingSaveError = true
            }
            return false
        }
    }

    /// Clear any previously captured error state and dismiss the alert.
    func clearError() {
        lastSaveError = nil
        lastSaveErrorMessage = nil
        isShowingSaveError = false
    }
}

// Lightweight helper for previews so views can inject a coordinator without app wiring.
extension SaveCoordinator {
    static var preview: SaveCoordinator {
        let sc = SaveCoordinator()
        sc.suppressAlerts = true
        return sc
    }
}
// MARK: - Global save error alert modifier
private struct SaveErrorAlertModifier: ViewModifier {
    @Environment(SaveCoordinator.self) private var saveCoordinator

    func body(content: Content) -> some View {
        content
            .alert("Couldn't Save", isPresented: Binding(
                get: { saveCoordinator.isShowingSaveError },
                set: { newValue in if !newValue { saveCoordinator.clearError() } }
            )) {
                Button("OK") { saveCoordinator.clearError() }
            } message: {
                Text(saveCoordinator.lastSaveErrorMessage ?? "Your change couldn't be saved. Try again.")
            }
    }
}

public extension View {
    /// Attach a global save error alert that listens to `SaveCoordinator`.
    func saveErrorAlert() -> some View {
        self.modifier(SaveErrorAlertModifier())
    }
}
