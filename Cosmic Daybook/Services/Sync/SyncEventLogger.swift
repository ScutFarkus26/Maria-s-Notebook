import Foundation

// MARK: - Sync Event Logger

/// Logs sync events (iCloud, Calendar, Reminders) for display in the sync history view.
/// Events are stored in UserDefaults as JSON: the 50 latest routine rows and,
/// apart from them, the 50 latest problems, so a busy hour of "Sent changes to
/// iCloud" can't push the errors out of the list (2026-12-12 review: the 50
/// rows reached back 55 minutes).
///
/// Two things keep this off the hot path. A repeat of a recent event — same
/// type, status, message and detail, still inside `coalesceWindow` — bumps
/// that event's count and moves it to the top instead of adding a row:
/// CloudKit reports "Got changes" once per imported batch, dozens of times a
/// second during an import, and sends and gets alternate, so matching only
/// the newest row let every pair through. And the JSON write to UserDefaults
/// is debounced, so a burst costs one encode rather than one per event.
@Observable
final class SyncEventLogger {
    static let shared = SyncEventLogger()

    struct SyncEvent: Codable, Identifiable, Sendable {
        let id: UUID
        /// The most recent occurrence.
        var timestamp: Date
        let type: String      // "cloudkit", "calendar", "reminders"
        let status: String    // "success", "error", "started"
        /// The plain-English line the history shows.
        let message: String
        /// Raw technical text (the system error, its domain and code), shown
        /// under the message in Sync History's Details. Nil for rows that have
        /// none, and for rows written before it existed.
        let detail: String?
        /// How many times this event repeated inside the coalesce window.
        var count: Int

        init(
            id: UUID = UUID(),
            timestamp: Date,
            type: String,
            status: String,
            message: String,
            detail: String? = nil,
            count: Int = 1
        ) {
            self.id = id
            self.timestamp = timestamp
            self.type = type
            self.status = status
            self.message = message
            self.detail = detail
            self.count = count
        }

        /// The line to show. Rows logged before 2026-10-03 carry developer
        /// wording ("Export completed", or a raw error with no `detail`);
        /// those read in plain words here, with the old text as the detail.
        var shownMessage: String {
            if let plain = Self.legacyLines[message] { return plain }
            guard status == "error", detail == nil else { return message }
            switch type {
            case "calendar": return "Couldn't sync with Calendar"
            case "reminders": return "Couldn't sync with Reminders"
            default: return "Couldn't sync with iCloud"
            }
        }

        /// The raw text under the line, if any.
        var shownDetail: String? {
            detail ?? (shownMessage == message ? nil : message)
        }

        private static let legacyLines: [String: String] = [
            "Remote changes received": "Got changes from iCloud",
            "Setup completed": "iCloud sync started",
            "Import completed": "Got changes from iCloud",
            "Export completed": "Sent changes to iCloud",
            "Manual sync initiated": "You tapped Sync Now",
            "Sync completed successfully": "Saved your changes for iCloud to send",
            "Sync failed after 5 retry attempts": "Sync kept failing, so it stopped trying for now"
        ]

        /// Rows written before `count` existed decode as a single occurrence.
        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: SyncEventCodingKeys.self)
            id = try container.decode(UUID.self, forKey: .id)
            timestamp = try container.decode(Date.self, forKey: .timestamp)
            type = try container.decode(String.self, forKey: .type)
            status = try container.decode(String.self, forKey: .status)
            message = try container.decode(String.self, forKey: .message)
            detail = try container.decodeIfPresent(String.self, forKey: .detail)
            count = try container.decodeIfPresent(Int.self, forKey: .count) ?? 1
        }
    }

    /// The most routine rows (anything but a problem) the list keeps.
    private let maxEvents = 50
    /// The most problems it keeps, apart from the routine rows.
    private let maxProblems = 50
    private let defaults: UserDefaults
    private let storageKey: String

    /// A repeat of the latest event inside this window folds into it.
    let coalesceWindow: TimeInterval

    /// Quiet period after the last change before the list is written out.
    let saveDelay: Duration

    /// Injectable clock so tests can step past the coalesce window.
    var now: () -> Date = { Date() }

    private(set) var events: [SyncEvent] = []
    private var saveTask: Task<Void, Never>?

    init(
        defaults: UserDefaults = .standard,
        storageKey: String = CloudKitEnvironment.scoped("SyncHistory.events"),
        coalesceWindow: TimeInterval = 30,
        saveDelay: Duration = .seconds(1)
    ) {
        self.defaults = defaults
        self.storageKey = storageKey
        self.coalesceWindow = coalesceWindow
        self.saveDelay = saveDelay
        loadEvents()
    }

    /// Adds a row. `message` is the plain line Sync History shows; `detail`
    /// is the raw text behind it, folded under Details.
    func log(_ type: String, status: String, message: String, detail: String? = nil) {
        let stamp = now()
        // Rows are newest first, so the ones still inside the window lead.
        let recent = events.prefix { stamp.timeIntervalSince($0.timestamp) < coalesceWindow }
        if let index = recent.firstIndex(where: {
            $0.type == type && $0.status == status && $0.message == message && $0.detail == detail
        }) {
            var repeated = events.remove(at: index)
            repeated.timestamp = stamp
            repeated.count += 1
            events.insert(repeated, at: 0)
        } else {
            let event = SyncEvent(timestamp: stamp, type: type, status: status, message: message, detail: detail)
            events.insert(event, at: 0)
            trim()
        }
        scheduleSave()
    }

    /// Drops the oldest rows past each cap, routine rows and problems apart.
    private func trim() {
        var routine = 0
        var problems = 0
        let kept = events.filter { event in
            if event.status == "error" {
                problems += 1
                return problems <= maxProblems
            }
            routine += 1
            return routine <= maxEvents
        }
        if kept.count != events.count { events = kept }
    }

    func clearHistory() {
        saveTask?.cancel()
        saveTask = nil
        events = []
        defaults.removeObject(forKey: storageKey)
    }

    /// Writes any pending change now instead of after `saveDelay`; nothing
    /// when none waits (it runs on every trip to the background).
    func flushPendingSave() {
        guard let saveTask else { return }
        saveTask.cancel()
        self.saveTask = nil
        saveEvents()
    }

    // MARK: - Persistence

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await Task.sleep(for: self.saveDelay)
            } catch {
                return // superseded by a newer change
            }
            self.saveEvents()
        }
    }

    private func loadEvents() {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([SyncEvent].self, from: data) else {
            return
        }
        events = decoded
    }

    private func saveEvents() {
        guard let data = try? JSONEncoder().encode(events) else { return }
        defaults.set(data, forKey: storageKey)
    }
}

/// Kept outside `SyncEvent` only to satisfy the one-level nesting rule.
private enum SyncEventCodingKeys: String, CodingKey {
    case id, timestamp, type, status, message, detail, count
}
