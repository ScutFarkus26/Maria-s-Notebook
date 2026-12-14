import CoreData
import Foundation

// MARK: - The "Syncing from iCloud…" note
//
// `isImportingFromCloud` shows the note during the first download into a fresh
// store (`FirstDownloadGate`). A setup or import event under way on the
// notebook's or the classroom share's store holds it; once none does, it goes
// after `cloudImportQuietPeriod` without import activity.
//
// An import event ends once what it fetched is in the store: a successful one
// means the device has caught up with iCloud, which `FirstDownloadGate` and
// `ImportWatermark` rely on too. A download still comes as several events
// (each store's setup, then each store's import, maybe more than one), with
// gaps between them, and the quiet period bridges those gaps and keeps a short
// import from flashing the note for a frame. Clearing the note as each event
// ended made it flash; clearing it as any import ended (2026-12-13) took it
// down when the classroom share's small import finished first, while the
// notebook was still downloading, and nothing raised it again (review of
// 2026-12-14).

/// A setup or import event under way: its store and kind.
nonisolated struct CloudImportKey: Hashable {
    let storeIdentifier: String
    let type: NSPersistentCloudKitContainer.EventType
}

extension CloudKitSyncStatusService {

    /// How long after a setup or import event finished a remote change still
    /// counts as records arriving, when none is in flight.
    static let importStreamWindow: TimeInterval = 30

    /// How long one setup or import event holds the note by itself: a backstop,
    /// far beyond any real download. A first download "can take minutes, or
    /// longer" (TN3163; one after a reset of this notebook ran about half an
    /// hour, `FirstDownloadGate`), but an import can also hang and never
    /// finish, and while one is in flight this device's own saves re-arm the
    /// quiet period too; past this the event no longer counts, so a hung
    /// import can't hold the note for good.
    static let cloudImportHoldLimit: TimeInterval = 2 * 60 * 60

    // MARK: Raising and clearing

    /// Marks first-download import activity: raises the note and (re)arms its
    /// quiet-period clear. A device that holds its data locally gets `setup`
    /// and `import` events on every launch, which are just noise, so this acts
    /// only during the first download into a fresh store (a new device, or
    /// after Reset Local Cache).
    func noteCloudImportActivity() {
        guard isFirstDownload else { return }
        if !isImportingFromCloud { isImportingFromCloud = true }
        armCloudImportClear()
    }

    /// (Re)arms the clear: once `cloudImportQuietPeriod` passes with no newer
    /// activity, the note goes, unless a setup or import still holds it; then
    /// the clear waits for the hold to run out, and that event's finish re-arms
    /// it sooner. Not gated on the first download: the notebook's import that
    /// ends the download opens the gate, and the note must still go.
    func armCloudImportClear() {
        cloudImportDebounceTask?.cancel()
        let quiet = cloudImportQuietPeriod
        cloudImportDebounceTask = Task { [weak self] in
            var wait = quiet
            while true {
                do {
                    try await Task.sleep(for: wait)
                } catch {
                    return  // cancelled by newer activity
                }
                guard let self, !Task.isCancelled else { return }
                guard let held = self.cloudImportHoldRemaining() else {
                    if self.isImportingFromCloud { self.isImportingFromCloud = false }
                    return
                }
                wait = .seconds(held)
            }
        }
    }

    /// How much longer, in seconds, the setup and import events in flight hold
    /// the note, or nil when none does (`cloudImportHoldLimit`).
    func cloudImportHoldRemaining(now: Date = Date()) -> TimeInterval? {
        guard let latest = cloudImportsInFlight.values.max() else { return nil }
        let remaining = Self.cloudImportHoldLimit - now.timeIntervalSince(latest)
        return remaining > 0 ? remaining : nil
    }

    // MARK: Remote changes

    /// Coalesces a burst of remote-change notifications into a single
    /// `handleRemoteChange` once they go quiet for `remoteChangeDebounce`.
    func scheduleRemoteChangeHandling() {
        pendingRemoteChangeTask?.cancel()
        pendingRemoteChangeTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await Task.sleep(for: self.remoteChangeDebounce)
            } catch {
                return // superseded by a newer notification
            }
            self.remoteChangeHandlingCount += 1
            self.handleRemoteChange()
        }
    }

    /// A burst of remote-change notifications has gone quiet. Core Data posts
    /// one for every write to the store, this device's own saves included, so
    /// it proves nothing about iCloud: it doesn't stamp a sync, clear the
    /// error, zero the waiting count or cancel the save's offline check. Only
    /// a successful import or export event does (`handleSuccessfulCloudKitEvent`).
    func handleRemoteChange(now: Date = Date()) {
        // While records may be arriving, they keep the note up until they
        // quiet. Otherwise this is one of this device's own saves, and it must
        // not hold the note up.
        guard isImportingFromCloud, cloudImportMayBeArriving(now: now) else { return }
        noteCloudImportActivity()
    }

    /// Whether a remote change now may be records arriving from iCloud: a
    /// setup or import holds the note, or one finished within
    /// `importStreamWindow` (measured from that finish, never extended).
    func cloudImportMayBeArriving(now: Date = Date()) -> Bool {
        if cloudImportHoldRemaining(now: now) != nil { return true }
        guard let finished = lastCloudImportFinishedAt else { return false }
        return now.timeIntervalSince(finished) < Self.importStreamWindow
    }

    // MARK: Events under way

    /// A setup or import event started: it's in flight, and during the first
    /// download it raises the note.
    func noteCloudImportStarted(
        type: NSPersistentCloudKitContainer.EventType, startDate: Date, storeIdentifier: String?
    ) {
        followCloudImportInFlight(type: type, isFinished: false, startDate: startDate, storeIdentifier: storeIdentifier)
        noteCloudImportActivity()
    }

    /// A setup or import event finished, failed ones included: it holds the
    /// note no longer, and the clear is re-armed, so the note goes once nothing
    /// else is in flight and the quiet period has passed, never in the frame
    /// the event ends. A successful setup raises it: the download follows.
    func noteCloudImportFinished(
        type: NSPersistentCloudKitContainer.EventType, succeeded: Bool, startDate: Date,
        storeIdentifier: String?, finishedAt: Date = Date()
    ) {
        followCloudImportInFlight(
            type: type, isFinished: true, startDate: startDate, storeIdentifier: storeIdentifier, endDate: finishedAt
        )
        if type == .setup, succeeded, isFirstDownload {
            noteCloudImportActivity()
        } else if isImportingFromCloud {
            armCloudImportClear()
        }
    }

    /// `followCloudImportInFlight` for one event as it arrives.
    func followCloudImportInFlight(_ event: CloudKitEventValues) {
        followCloudImportInFlight(
            type: event.type, isFinished: event.isFinished, startDate: event.startDate,
            storeIdentifier: event.storeIdentifier, endDate: event.endDate
        )
    }

    /// Keeps `cloudImportsInFlight` and `lastCloudImportFinishedAt` in step
    /// with one setup or import event. Only the notebook's and the classroom
    /// share's stores count: an event of any other store (the temporary ones
    /// set up and torn down at launch) might never finish, and would hold the
    /// note. Safe to call more than once for the same event: a finish takes
    /// out only its own start or an older one, so an event buffered until
    /// `configure` and handled then can't take out a newer start.
    func followCloudImportInFlight(
        type: NSPersistentCloudKitContainer.EventType, isFinished: Bool, startDate: Date,
        storeIdentifier: String?, endDate: Date? = nil
    ) {
        guard type == .setup || type == .import else { return }
        if isFinished {
            let finished = endDate ?? Date()
            lastCloudImportFinishedAt = max(lastCloudImportFinishedAt ?? finished, finished)
        }
        guard let storeIdentifier, syncedStore(forIdentifier: storeIdentifier) != .other else { return }
        let key = CloudImportKey(storeIdentifier: storeIdentifier, type: type)
        if isFinished {
            if let started = cloudImportsInFlight[key], started <= startDate { cloudImportsInFlight[key] = nil }
        } else if cloudImportsInFlight[key].map({ $0 < startDate }) ?? true {
            cloudImportsInFlight[key] = startDate
        }
    }
}
