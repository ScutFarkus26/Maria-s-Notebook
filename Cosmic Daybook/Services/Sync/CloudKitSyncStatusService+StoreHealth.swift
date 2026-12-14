import CoreData
import Foundation
import OSLog

// MARK: - Per-store health

extension CloudKitSyncStatusService {

    /// Which store an `NSPersistentCloudKitContainer` event belongs to. Before
    /// `configure` (a launch with no window: Siri, the MCP server), the stack
    /// whose stores opened, so an attach that fails then still names its store.
    func syncedStore(forIdentifier identifier: String?) -> SyncedStore {
        if let syncedStoreResolver { return syncedStoreResolver(identifier) }
        let stack = coreDataStack ?? earlyCaptureStack
        return SyncedStore(
            identifier: identifier,
            notebookIdentifier: stack?.privatePersistentStore?.identifier,
            classroomShareIdentifier: stack?.sharedPersistentStore?.identifier
        )
    }

    static func eventTypeName(_ type: NSPersistentCloudKitContainer.EventType) -> String {
        switch type {
        case .setup: return "Setup"
        case .import: return "Import"
        case .export: return "Export"
        @unknown default: return "Unknown"
        }
    }

    // MARK: - The stopped flag

    /// Where some of the stops in `stoppedSince` came from.
    struct StopSources {
        /// Stores an attach to the classroom share found dead. Another Apple
        /// Account signing in keeps these: the attach found this process's own
        /// container dead, whoever is signed in (bug hunt 2026-10-10, #8).
        var byAttach: Set<SyncedStore> = []
        /// Stores `receive` marked stopped before `configure`, as the events
        /// arrived (bug hunt 2026-10-10, #1): dropped again if `configure`
        /// brings another stack, whose stores those events said nothing about.
        var beforeConfigure: Set<SyncedStore> = []
        /// Of those, the ones marked while no stack was known (so named
        /// `.other`): `beginEarlyEventCapture` follows their events again.
        var withoutStack: Set<SyncedStore> = []
    }

    /// Whether a failed event means the store's mirroring delegate is dead:
    ///   1. A setup failure: the delegate threw while starting. Not one for
    ///      want of an iCloud account (134400) or a network, which is account
    ///      or connection state and runs again once that's back (TN3164).
    ///   2. NSCocoaErrorDomain 134421: "Export encountered an unhandled
    ///      exception while analyzing history in the store".
    ///   3. NSCocoaErrorDomain 134406: a request "was aborted because the
    ///      mirroring delegate never successfully initialized", the shape seen
    ///      when the store becomes unreadable mid-session (another process
    ///      migrated it underneath us).
    ///   4. The message says "never successfully initialized" (belt and
    ///      braces), matched case-insensitively: Core Data spells it
    ///      lower-case inside 134406's description.
    static func marksMirroringDead(type: NSPersistentCloudKitContainer.EventType, error: any Error) -> Bool {
        let nsError = error as NSError
        if type == .setup { return !CloudKitStoreHealth.isAccountOrNetworkFailure(error) }
        if nsError.domain == NSCocoaErrorDomain, nsError.code == 134_421 || nsError.code == 134_406 { return true }
        let description = nsError.localizedDescription
        return description.range(of: "never successfully initialized", options: .caseInsensitive) != nil
    }

    /// The stores in `stoppedSince`.
    var stoppedStores: Set<SyncedStore> { Set(stoppedSince.keys) }

    /// `store`'s mirroring delegate died, as of `date` (a failed event's
    /// start, or now): sets `mirroringDelegateFailed` until that store next
    /// imports or exports successfully in an event that started after it.
    func markMirroringStopped(by store: SyncedStore, at date: Date = Date()) {
        Self.logger.error("CloudKit mirroring delegate marked as failed: \(store.displayName, privacy: .public)")
        // The latest time counts: only a success after it says the delegate works again.
        if let since = stoppedSince[store], since >= date { return }
        stoppedSince[store] = date
    }

    /// An attach to the classroom share (`ClassroomShareAttach`) found the
    /// mirroring delegate dead. Named by the store the attach ran against,
    /// which for the guide's attaches is the private store (the notebook), so
    /// only that store's next successful import or export clears it; the
    /// classroom share's syncing says nothing about it (bug hunt 2026-10-09,
    /// #2). A store this service can't name (`.other`) holds the flag for the
    /// session. Dated now: an attach before `configure` (Siri in the
    /// background) is followed by the launch's own events, handed over late,
    /// and a success among them that started before now proves nothing.
    /// Kept across another Apple Account signing in (`resetForNewAccount`).
    func markMirroringStopped(byAttachToStoreWithIdentifier identifier: String) {
        let store = syncedStore(forIdentifier: identifier)
        markMirroringStopped(by: store)
        stopSources.byAttach.insert(store)
    }

    /// `store` imported or exported successfully in an event that began at
    /// `start`, so its delegate works: it no longer holds the stopped flag,
    /// which clears once no store does. Only an event that began after the
    /// store was found dead counts. A setup event alone never clears it
    /// (Apple documents no such recovery). Once nothing stops or holds
    /// filing, what waits for the classroom share goes in now, rather than at
    /// the next save or remote change (bug hunt 2026-10-10, #5).
    func clearMirroringStopped(by store: SyncedStore, eventStartedAt start: Date) {
        // Checked first: this runs on every successful import and export.
        guard let since = stoppedSince[store] else { return }
        guard start > since else {
            Self.logger.notice("\(store.displayName, privacy: .public) synced in an event from before it stopped")
            return
        }
        stoppedSince[store] = nil
        stopSources.byAttach.remove(store)
        guard stoppedSince.isEmpty else { return }
        Self.logger.notice("CloudKit sync is running again: \(store.displayName, privacy: .public) synced")
        SyncEventLogger.shared.log("cloudkit", status: "success", message: "iCloud sync is running again")
        if shareFilingHold == nil { filingHooks.wakeFiling() }
    }

    // MARK: - Another Apple Account

    /// Another Apple Account signed in while the app runs. What this service
    /// knew (when it last synced, which stores failed, the stopped flag, the
    /// shown error, the waiting count) was the old account's. What holds
    /// filing into the classroom share (`shareFilingHold`) stays: the pause
    /// until reopening is for the life of the process, and a store waiting for
    /// its account clears on its own once it has set up and synced. So does a
    /// stop an attach found (`StopSources.byAttach`): `share(_:to:)` found
    /// this process's container dead, and the new account doesn't revive it
    /// (bug hunt 2026-10-10, #8). It clears as any stop does.
    func resetForNewAccount() {
        Self.logger.notice("The iCloud account changed: sync status starts over for the new account")
        syncDatePersistTask?.cancel()
        syncDatePersistTask = nil
        unpersistedSyncDate = nil
        syncDatePersistedAt = nil
        UserDefaults.standard.removeObject(forKey: UserDefaultsKeys.cloudKitLastSuccessfulSyncDate)
        // The old account's imports and exports say nothing about the new
        // one's download: dedup ties and orphan graces would count them, and
        // the purge would trust its export dates.
        UserDefaults.standard.removeObject(forKey: UserDefaultsKeys.cloudKitLastSuccessfulImportStartByStore)
        UserDefaults.standard.removeObject(forKey: UserDefaultsKeys.cloudKitLastSuccessfulExportStartByStore)
        lastSuccessfulSync = nil
        cloudImportsInFlight = [:]
        lastCloudImportFinishedAt = nil
        storeHealth = CloudKitStoreHealth()
        let foundByAttach = stoppedSince.filter { stopSources.byAttach.contains($0.key) }
        if stoppedSince != foundByAttach { stoppedSince = foundByAttach }
        stopSources.beforeConfigure = []
        stopSources.withoutStack = []
        if pendingSyncCount != 0 { pendingSyncCount = 0 }
        clearError()
    }
}
