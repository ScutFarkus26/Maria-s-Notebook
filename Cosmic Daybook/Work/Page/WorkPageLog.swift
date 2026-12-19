// WorkPageLog.swift
// The Work page's one write: a button (Done, Keep practicing, Set aside) or
// a move on the board, logged on some rows in one save through
// `WorkLogService`, with Undo in the toast and on Edit › Undo (⌘Z), which
// stays after the toast has gone. Whichever is used first takes it back; the
// other then does nothing. Shared by the children's lists
// (`ChildrenWorkView`) and the board (`WorkBoardView`), so a tick on a card
// is the same write as the Done button.

import CoreData
import Foundation

@MainActor
struct WorkPageLog {
    let context: NSManagedObjectContext
    let saveCoordinator: SaveCoordinator
    let toasts: ToastService
    /// The window's, so the write goes on Edit › Undo too.
    let undoManager: UndoManager?

    /// Logs `status` on `rows`. `toast` words the toast and the Undo menu
    /// item from the number of rows logged.
    func log(_ rows: [CDWorkModel], as status: WorkStatus, toast: (Int) -> String) {
        let context = context
        let saveCoordinator = saveCoordinator
        let toasts = toasts
        let undoManager = undoManager
        do {
            let receipt = try WorkLogService.log(
                rows.map { WorkLogService.Entry(work: $0, status: status) },
                context: context, saveCoordinator: saveCoordinator
            )
            let step = LoggedStep(receipt.token)
            let takeBack = {
                guard let token = step.take() else { return }
                do {
                    try WorkLogService.undo(token, context: context, saveCoordinator: saveCoordinator)
                } catch {
                    toasts.showError("Couldn't undo that. Try again.")
                }
            }
            let words = toast(receipt.rows)
            toasts.show(words, type: .success, duration: 5, undoAction: {
                undoManager?.removeAllActions(withTarget: step)
                takeBack()
            })
            if let undoManager {
                undoManager.registerUndo(withTarget: step) { _ in
                    // Undo runs on the main thread, from the menu or the keyboard.
                    MainActor.assumeIsolated { takeBack() }
                }
                undoManager.setActionName(words)
            }
        } catch {
            toasts.showError("Couldn't save that. Try again.")
        }
    }
}

/// One logged write's receipt, shared by the toast's Undo and Edit › Undo
/// so it is taken back once: a second undo of a spent receipt would put back
/// rows the guide has changed since.
private final class LoggedStep {
    private var token: WorkLogService.UndoToken?

    init(_ token: WorkLogService.UndoToken) {
        self.token = token
    }

    /// The receipt, the first time only.
    func take() -> WorkLogService.UndoToken? {
        defer { token = nil }
        return token
    }
}
