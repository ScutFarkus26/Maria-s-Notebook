//
//  MCPNotebookTools+Problems.swift
//  Cosmic Daybook
//
//  Every problem the notebook has recorded, for Claude: Sync History's
//  (iCloud, the classroom share, Calendar) and the rest (`ProblemLog`: saves,
//  backups and restores, Tide, ParentLocker, the notebook not opening, and
//  every error message shown on screen). Danny, 2026-12-13: "all errors
//  should be readable by mcp".
//

import Foundation

extension MCPNotebookTools {

    static func problemsTool() -> MCPToolDefinition {
        MCPToolDefinition(
            name: "problems",
            title: "Problems",
            description: "Every problem the notebook has recorded on this device, newest first: sync "
                + "(iCloud, the classroom share, Calendar), saves, backups and restores, Tide, ParentLocker, "
                + "the notebook not opening, and every error message the app showed. Each with when, how "
                + "often, the plain line the guide saw and the technical detail behind it. Use this when the "
                + "guide asks what went wrong, or why something didn't work.",
            inputSchema: ["type": "object", "properties": [:]],
            annotations: .readOnly,
            handler: { _ in
                describeProblems()
            }
        )
    }

    /// The problems in `syncHistory` and `problems`, merged newest first, after
    /// the error that kept the notebook from opening last time, if one did.
    static func describeProblems(
        syncHistory: SyncEventLogger = .shared,
        problems: SyncEventLogger = ProblemLog.shared,
        defaults: UserDefaults = .standard
    ) -> String {
        var lines: [String] = []
        if let storeError = nonEmpty(defaults.string(forKey: UserDefaultsKeys.lastStoreErrorDescription)) {
            lines.append("The notebook couldn't open its data at its last failed launch: \(storeError)")
        }
        let events = (syncHistory.events + problems.events)
            .filter { $0.status == "error" }
            .sorted { $0.timestamp > $1.timestamp }
        guard !events.isEmpty else {
            lines.append("No problems recorded on this device.")
            return lines.joined(separator: "\n")
        }
        lines.append("\(events.count) problem(s) recorded on this device, newest first:")
        for event in events {
            let repeats = event.count > 1 ? " (\(event.count) times, latest)" : ""
            var line = "  \(dayString(event.timestamp)) at \(timeString(event.timestamp))\(repeats) — "
                + "\(areaName(event.type)): \(event.shownMessage)"
            if let detail = nonEmpty(event.shownDetail) { line += " — \(detail)" }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    /// The part of the app a problem came from, as the guide would name it.
    private static func areaName(_ type: String) -> String {
        switch type {
        case "cloudkit": return "iCloud sync"
        case "calendar": return "Calendar"
        case "reminders": return "Reminders"
        case "save": return "Saving"
        case "backup": return "Backup"
        case "restore": return "Restore"
        case "tide": return "Tide"
        case "parentlocker": return "ParentLocker"
        case "notebook": return "Opening the notebook"
        case "app": return "Message shown"
        default: return type
        }
    }
}
