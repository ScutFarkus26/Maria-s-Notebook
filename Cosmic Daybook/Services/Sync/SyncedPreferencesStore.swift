// swiftlint:disable file_length
import Foundation
import OSLog
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Manages preferences that sync across devices via iCloud Key-Value Storage.
///
/// Best Practices:
/// - Use for user preferences that should sync (settings, colors, thresholds)
/// - KVS has a 1MB total limit across all keys
/// - Reads fall back to UserDefaults when KVS holds no value for that key, so a value
///   written before the key started syncing is still found. Nothing fills that fallback
///   any more: the one-time UserDefaults→KVS migration copied values across, left the
///   originals in place, and was itself removed once it had run. Removing a key clears
///   the leftover too, so an unset preference stays unset.
@Observable
public final class SyncedPreferencesStore {
    public static let shared = SyncedPreferencesStore()

    let kvStore = NSUbiquitousKeyValueStore.default
    let userDefaults = UserDefaults.standard
    let logger = Logger.syncedPreferences

    // MARK: - Quota Monitoring

    /// Maximum allowed size for iCloud KVS (1MB = 1,048,576 bytes)
    private static let kvsMaxBytes: Int = 1_048_576

    /// Warning threshold (80% of max = ~838KB)
    private static let kvsWarningThreshold: Double = 0.80

    /// Quota status for UI display
    public private(set) var quotaUsageBytes: Int = 0
    public private(set) var quotaUsagePercent: Double = 0.0
    public private(set) var isQuotaWarning: Bool = false
    public private(set) var isQuotaViolation: Bool = false

    /// Bumped on every write and on every change synced in from another device.
    /// `SyncedAppStorage` reads it so Observation registers the view as a dependent —
    /// nothing else in this class is observable, so without it a preference change
    /// never redraws the controls that show it. Preference writes are rare, so one
    /// counter for all keys costs less than tracking each key separately.
    public private(set) var changeCount: Int = 0
    
    /// Keys that should sync across devices
    static let syncedKeys: Set<String> = [
        // Attendance Email
        "AttendanceEmail.enabled",
        "AttendanceEmail.to",
        "AttendanceEmail.from",
        "AttendanceEmail.nameOrder",
        "AttendanceEmail.groupByLevel",
        "AttendanceEmail.deadlineMinutes",
        "AttendanceEmail.sendMethod",
        "AttendanceEmail.parentLockerSite",

        // Attendance
        "Attendance.sortKey",
        "Attendance.groupsByLevel",

        // Order requests
        "Orders.recipientName",
        "Orders.recipientEmail",
        "Orders.signOffName",
        "Orders.ccEmail",
        "Orders.messageTemplate",
        
        // CDLesson Age Settings
        "LessonAge.warningDays",
        "LessonAge.overdueDays",
        "LessonAge.freshColorHex",
        "LessonAge.warningColorHex",
        "LessonAge.overdueColorHex",
        
        // Work Age Settings
        "WorkAge.warningDays",
        "WorkAge.overdueDays",
        "WorkAge.freshColorHex",
        "WorkAge.warningColorHex",
        "WorkAge.overdueColorHex"
    ]
    
    /// Key prefixes that should sync across devices (for dynamic keys like per-date locks)
    static let syncedKeyPrefixes: [String] = [
        "Attendance.locked.",
        // Each area's sub-area order (Class Grid Move Up / Move Down, the map's drag,
        // reorder_lessons' sub_areas), since 2026-11-09.
        FilterOrderStore.sequenceOrderKeyPrefix,
        // The year-plan entries each child's departure skipped, so re-enrolling
        // her on any device un-skips just those (domain logic review R7). Then the
        // Up next trial's strand picks, lesson marks and day marks (UpNextLedger).
        DepartureSkipLedger.keyPrefix, UpNextLedger.keyPrefix,
        // The Jewish school add-on's switches (Settings › Add-ons), since 2026-12-04,
        // and the Merged classes add-on's switch and settings, since 2026-12-14.
        JudaicAddOnFlags.keyPrefix, MergedClassesFlags.keyPrefix
    ]
    
    @ObservationIgnored private var changeTask: Task<Void, Never>?
    @ObservationIgnored private var lifecycleTask: Task<Void, Never>?
    
    // ENERGY OPTIMIZATION: Batch sync operations to reduce network activity
    // Instead of syncing immediately on every set(), we debounce and batch multiple changes
    private var syncTask: Task<Void, Never>?
    private var pendingSyncKeys: Set<String> = []
    
    private init() {
        // Observe external changes (sync from other devices)
        observeExternalChanges()

        // Sync changes to KVS
        synchronize()

        // Calculate initial quota usage
        updateQuotaUsage()

        // Set up app lifecycle observers to ensure sync on backgrounding
        #if os(iOS)
        lifecycleTask = Task { [weak self] in
            let resignations = NotificationCenter.default
                .notifications(named: UIApplication.willResignActiveNotification)
                .map { _ in () }
            for await _ in resignations {
                self?.flushPendingSync()
            }
        }
        #endif
    }
    
    deinit {
        changeTask?.cancel()
        lifecycleTask?.cancel()
    }
    
    // MARK: - External Change Observation
    
    /// Observes changes from other devices via NSUbiquitousKeyValueStoreDidChangeExternallyNotification
    private func observeExternalChanges() {
        changeTask = Task { [weak self] in
            guard let kvStore = self?.kvStore else { return }
            // `NSUbiquitousKeyValueStore` is explicitly non-Sendable, so it can't
            // be the sequence's `object:` filter; match the poster by identity in
            // the transform instead. Notification is not Sendable either — pull
            // the reason and changed keys out there so this main-actor loop only
            // receives values.
            let kvStoreID = ObjectIdentifier(kvStore)
            let changes = NotificationCenter.default
                .notifications(named: NSUbiquitousKeyValueStore.didChangeExternallyNotification)
                .map { Self.externalChange(in: $0, from: kvStoreID) }
            for await change in changes {
                guard let self, let change else { continue }
                self.handleExternalChange(reason: change.reason, changedKeys: change.changedKeys)
            }
        }
    }

    /// The change reason and (for server changes) the changed keys carried by
    /// a key-value-store did-change-externally notification posted by the
    /// store `storeID` identifies; nil for any other poster.
    private nonisolated static func externalChange(
        in notification: Notification,
        from storeID: ObjectIdentifier
    ) -> (reason: Int, changedKeys: [String]?)? {
        guard let object = notification.object as AnyObject?, ObjectIdentifier(object) == storeID,
              let userInfo = notification.userInfo,
              let reason = userInfo[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int else { return nil }
        return (reason, userInfo[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String])
    }

    /// Internal for the tests, which hand it a reason as the notification would.
    func handleExternalChange(reason: Int, changedKeys: [String]?) {
        // NSUbiquitousKeyValueStoreChangeReasonKey values:
        // 0 = serverChange, 1 = initialSyncChange, 2 = quotaViolationChange, 3 = accountChange
        if reason == NSUbiquitousKeyValueStoreInitialSyncChange {
            // iCloud's values arrived on a device that had none (a new device,
            // or after an account switch), and the first download may still be
            // under way: Apple says not to write during it. Redraw with what's
            // there now, and announce nothing, so no listener answers a
            // half-downloaded set of preferences with a write. A later server
            // change carries the rest.
            logger.info("iCloud's preferences arrived on this device for the first time")
            FilterOrderStore.noteExternalChange(changedKeys: nil)
            noteChange()
            updateQuotaUsage()
        } else if reason == 0 { // serverChange - changes came from another device
            if let changedKeys {
                logger.info("Received \(changedKeys.count) preference changes from iCloud")
                // Before the post, so a screen reloading on it reads the new order.
                FilterOrderStore.noteExternalChange(changedKeys: changedKeys)
                // Post notification so views can update
                NotificationCenter.default.post(
                    name: .syncedPreferencesDidChange,
                    object: self,
                    userInfo: ["changedKeys": changedKeys]
                )
            }
            // Update quota after receiving changes
            Task {
                self.noteChange()
                self.updateQuotaUsage()
            }
        } else if reason == 2 { // quotaViolationChange - storage limit exceeded
            logger.error("iCloud KVS quota violation detected!")
            Task {
                self.isQuotaViolation = true
                self.updateQuotaUsage()
                // Post notification for UI to display warning
                NotificationCenter.default.post(
                    name: .syncedPreferencesQuotaViolation,
                    object: self
                )
            }
        } else if reason == 3 { // accountChange - user changed iCloud account
            logger.info("iCloud account changed, reloading preferences")
            FilterOrderStore.noteExternalChange(changedKeys: nil)
            Task {
                self.noteChange()
                self.updateQuotaUsage()
            }
        }
    }
    
    // MARK: - Public API
    
    /// Gets a value from synced storage (KVS) with fallback to UserDefaults
    public func get(key: String) -> Any? {
        if isSynced(key: key) {
            // Try KVS first
            if let value = kvStore.object(forKey: key) {
                return value
            }
            // Fallback to UserDefaults (for migration period)
            return userDefaults.object(forKey: key)
        } else {
            // Not a synced key, use UserDefaults
            return userDefaults.object(forKey: key)
        }
    }
    
    /// Every key currently stored under `prefix`, in iCloud KVS or (for keys that
    /// predate syncing) UserDefaults. Backups use this for dynamic per-date keys.
    public func storedKeys(withPrefix prefix: String) -> Set<String> {
        var keys = Set(kvStore.dictionaryRepresentation.keys.filter { $0.hasPrefix(prefix) })
        keys.formUnion(userDefaults.dictionaryRepresentation().keys.filter { $0.hasPrefix(prefix) })
        return keys
    }

    /// Sets a value in synced storage (KVS) for synced keys, UserDefaults otherwise
    /// ENERGY OPTIMIZATION: Batches sync operations instead of syncing immediately
    @discardableResult
    public func set(_ value: Any?, forKey key: String) -> Bool {
        if isSynced(key: key) {
            // Store in KVS immediately (local storage)
            if let value {
                kvStore.set(value, forKey: key)
            } else {
                kvStore.removeObject(forKey: key)
                // `get(key:)` falls back to UserDefaults for a synced key, and the one-time
                // migration copied values into KVS without clearing the originals. Skipping
                // this would make removal uncover whatever the key held before it started
                // syncing, rather than unset it — an unlocked attendance day locking itself
                // straight back up, for instance.
                userDefaults.removeObject(forKey: key)
            }
            
            // Track this key for batched sync
            pendingSyncKeys.insert(key)

            // Schedule a debounced sync (1.5 seconds - balances responsiveness with energy efficiency)
            scheduleBatchedSync()

            noteChange()
            return true
        } else {
            // Not a synced key, use UserDefaults
            if let value {
                userDefaults.set(value, forKey: key)
            } else {
                userDefaults.removeObject(forKey: key)
            }
            noteChange()
            return true
        }
    }

    /// Redraws every view holding a `SyncedAppStorage` value. The new value is already
    /// in the store, so readers pick it up as soon as they re-evaluate.
    private func noteChange() {
        changeCount &+= 1
    }
    
    /// Schedules a batched sync operation after a delay
    private func scheduleBatchedSync() {
        // Cancel any pending sync task
        syncTask?.cancel()
        
        // Schedule a new batched sync
        syncTask = Task {
            do {
                // Wait 1.5 seconds to batch multiple rapid changes
                try await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled else { return }
                flushPendingSync()
            } catch {
                // Task was cancelled, ignore
            }
        }
    }
    
    /// Immediately syncs all pending keys to iCloud
    private func flushPendingSync() {
        syncTask?.cancel()
        syncTask = nil
        
        guard !pendingSyncKeys.isEmpty else { return }
        
        let synced = synchronize()
        if synced {
            pendingSyncKeys.removeAll()
        } else {
            let count = self.pendingSyncKeys.count
            logger.warning("Failed to sync \(count) preferences to iCloud, will retry on next change")
            // Keep pending keys to retry later
        }
    }
    
    /// Synchronizes KVS with iCloud
    @discardableResult
    public func synchronize() -> Bool {
        let result = kvStore.synchronize()
        // Update quota after sync
        updateQuotaUsage()
        return result
    }

    // MARK: - Quota Monitoring

    /// Updates the quota usage metrics by calculating the approximate size of all KVS data
    public func updateQuotaUsage() {
        let dict = kvStore.dictionaryRepresentation
        var totalBytes = 0

        for (key, value) in dict {
            // Estimate key size (UTF-8 encoded)
            totalBytes += key.utf8.count

            // Estimate value size based on type
            totalBytes += estimateSize(of: value)
        }

        quotaUsageBytes = totalBytes
        quotaUsagePercent = Double(totalBytes) / Double(Self.kvsMaxBytes)
        isQuotaWarning = quotaUsagePercent >= Self.kvsWarningThreshold

        if isQuotaWarning && !isQuotaViolation {
            logger.warning("iCloud KVS usage at \(Int(self.quotaUsagePercent * 100))% (\(totalBytes) bytes)")
        }
    }

    /// Estimates the size in bytes of a value stored in KVS
    private func estimateSize(of value: Any) -> Int {
        switch value {
        case let string as String:
            return string.utf8.count
        case let data as Data:
            return data.count
        case let array as [Any]:
            return array.reduce(0) { $0 + estimateSize(of: $1) }
        case let dict as [String: Any]:
            return dict.reduce(0) { $0 + $1.key.utf8.count + estimateSize(of: $1.value) }
        case _ as Bool:
            return 1
        case _ as Int, _ as Int64:
            return 8
        case _ as Double, _ as Float:
            return 8
        case let date as Date:
            // Dates are typically stored as TimeInterval (Double)
            return 8 + "\(date)".utf8.count
        default:
            // Fallback: serialize to estimate
            do {
                let data = try NSKeyedArchiver.archivedData(withRootObject: value, requiringSecureCoding: false)
                return data.count
            } catch {
                logger.warning("Failed to archive value for size estimation: \(error, privacy: .public)")
                return 64 // Conservative estimate for unknown types
            }
        }
    }

    /// Removes a value from synced storage
    public func remove(key: String) {
        set(nil, forKey: key)
    }
    
    /// Checks if a key is configured to sync (exact match or prefix match)
    public func isSynced(key: String) -> Bool {
        // Check exact match first
        if Self.syncedKeys.contains(key) {
            return true
        }
        // Check prefix match for dynamic keys
        for prefix in Self.syncedKeyPrefixes where key.hasPrefix(prefix) {
            return true
        }
        return false
    }
    
}

// MARK: - Type-Safe Convenience Methods

extension SyncedPreferencesStore {

    public func bool(forKey key: String) -> Bool {
        if let value = get(key: key) as? Bool {
            return value
        }
        return false
    }

    public func string(forKey key: String) -> String? {
        return get(key: key) as? String
    }

    public func set(_ value: Bool, forKey key: String) {
        set(value as Any?, forKey: key)
    }

    public func set(_ value: Int, forKey key: String) {
        set(value as Any?, forKey: key)
    }

    public func set(_ value: String?, forKey key: String) {
        set(value as Any?, forKey: key)
    }
}

// MARK: - Notification Name

extension Notification.Name {
    /// Posted when synced preferences change from another device
    nonisolated public static let syncedPreferencesDidChange = Notification.Name("syncedPreferencesDidChange")
    /// Posted when iCloud KVS quota is violated (1MB limit exceeded)
    nonisolated public static let syncedPreferencesQuotaViolation = Notification.Name("syncedPreferencesQuotaViolation")
}

// MARK: - Property Wrapper for SwiftUI

/// Property wrapper that automatically syncs preferences via iCloud Key-Value Storage
/// Usage: @SyncedAppStorage("key") var value: Type = defaultValue
@propertyWrapper
public struct SyncedAppStorage<T>: DynamicProperty {
    private var store = SyncedPreferencesStore.shared
    private let key: String
    private let defaultValue: T
    
    public init(wrappedValue: T, _ key: String) {
        self.key = key
        self.defaultValue = wrappedValue
    }
    
    public var wrappedValue: T {
        get {
            // Registers the view with Observation. The store reads straight through to
            // KVS/UserDefaults, which SwiftUI can't see, so this counter is the only
            // thing that tells it the value it drew is stale.
            _ = store.changeCount

            // Check if key exists first
            let existingValue = store.get(key: key)
            
            // Use conditional casts for type safety
            if T.self == Bool.self, let boolValue = existingValue as? Bool {
                return boolValue as? T ?? defaultValue
            } else if T.self == Int.self, let intValue = existingValue as? Int {
                return intValue as? T ?? defaultValue
            } else if T.self == Double.self, let doubleValue = existingValue as? Double {
                return doubleValue as? T ?? defaultValue
            } else if T.self == String.self, let stringValue = existingValue as? String {
                return stringValue as? T ?? defaultValue
            } else if let value = existingValue as? T {
                return value
            }
            return defaultValue
        }
        nonmutating set {
            store.set(newValue as Any?, forKey: key)
        }
    }
    
    public var projectedValue: Binding<T> {
        Binding(
            get: { wrappedValue },
            set: { wrappedValue = $0 }
        )
    }
}
