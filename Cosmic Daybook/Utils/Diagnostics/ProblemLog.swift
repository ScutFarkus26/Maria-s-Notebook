import Foundation

/// The notebook's problems outside Sync History: failed saves and backups,
/// Tide and ParentLocker trouble, and every error message shown on screen.
/// Kept like Sync History (the latest 50 problems, repeats folded) so Claude
/// can read them all through `notebook_status` › `problems`, with Sync
/// History's own (Danny, 2026-12-13: "all errors should be readable by mcp").
enum ProblemLog {
    static let shared = SyncEventLogger(storageKey: CloudKitEnvironment.scoped("ProblemLog.events"))

    /// Points `ProblemReport` at this log. Called once, first thing at launch.
    static func install() {
        ProblemReport.sink = { area, message, detail in
            shared.log(area, status: "error", message: message, detail: detail)
        }
    }
}
