import SwiftUI
import OSLog

/// Advanced › Repairs: Clean Up Leftovers… (Mac only) and "Re-download from
/// iCloud" (Reset Local Cache), the only known recovery when
/// `NSPersistentCloudKitContainer`'s mirroring delegate fails to initialize
/// (`NSCocoaErrorDomain 134421`, "Never successfully initialized").
///
/// The actual reset can't run while the container is loaded, so the row just
/// arms a UserDefaults flag and asks the guide to relaunch. On the next
/// launch, `CoreDataStack.init` sees the flag, destroys the on-disk stores and
/// clears the migration flags, then clears the flag. The container
/// reconstitutes from CloudKit. With iCloud sync off there is nothing to
/// download and the reset would delete the only copy, so the row says that
/// instead. When sync stopped for a reason re-downloading can't fix (iCloud
/// refused the changes), the section says so (`SyncStoppedAdvice`).
struct RepairsSection: View {
    private static let logger = Logger.databaseMaintenance

    @Environment(\.dependencies) private var dependencies
    @State private var showingResetConfirmation = false
    @State private var showingRelaunchPrompt = false
    #if os(macOS)
    @State private var showingCleanup = false
    #endif

    // @AppStorage, not a computed read of UserDefaults, so arming or cancelling
    // redraws the row straight away.
    @AppStorage(UserDefaultsKeys.resetLocalCacheOnLaunch) private var isResetArmed = false
    @AppStorage(UserDefaultsKeys.enableCloudKitSync) private var isSyncEnabled = true
    #if DEBUG
    @State private var showingInMemoryConfirmation = false
    @AppStorage(UserDefaultsKeys.useInMemoryStoreOnce) private var isInMemoryArmed = false
    #endif

    /// Sync stopped for a reason re-downloading won't fix: its advice, which says not to.
    private var stoppedAdvice: SyncStoppedAdvice? {
        let sync = dependencies.cloudKitSyncStatusService
        guard sync.mirroringDelegateFailed else { return nil }
        let advice = SyncStoppedAdvice.make(health: sync.storeHealth)
        return advice.suggestsRedownload ? nil : advice
    }

    var body: some View {
        Section {
            #if os(macOS)
            Button("Clean Up Leftovers…") { showingCleanup = true }
                .settingsAnchor(.cleanUp)
                .sheet(isPresented: $showingCleanup) {
                    NotebookCleanupSheet()
                }
            #endif
            redownloadRow
                .settingsAnchor(.maintenance)
            if let stoppedAdvice {
                Text(stoppedAdvice.message)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            #if DEBUG
            inMemoryRow
            #endif
        } header: {
            Text("Repairs")
        } footer: {
            Text(
                "Only if this device looks out of date. Throws away this device's copy and downloads a "
                    + "fresh one. Changes that haven't synced yet are lost."
            )
        }
        .confirmationDialog(
            "Re-download from iCloud?",
            isPresented: $showingResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("Re-download Next Time", role: .destructive) {
                isResetArmed = CoreDataStack.armLocalCacheReset(source: "Settings.RepairsSection")
                showingRelaunchPrompt = isResetArmed
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text(
                "When you next open the app, this device's copy of your notebook is thrown away and a " +
                "fresh one downloads from iCloud. Changes that haven't reached iCloud yet are lost. " +
                "With a big classroom or a slow connection this can take several minutes."
            )
        }
        .alert("Quit and Reopen Cosmic Daybook", isPresented: $showingRelaunchPrompt) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(relaunchInstructions)
        }
        #if DEBUG
        .confirmationDialog(
            "Use in-memory store next launch?",
            isPresented: $showingInMemoryConfirmation,
            titleVisibility: .visible
        ) {
            Button("Use In-Memory Next Launch", role: .destructive) {
                isInMemoryArmed = true
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text(
                "On the next launch only, the app runs with a temporary in-memory database for " +
                "diagnostics. Nothing you do in that session is saved. Relaunch again afterward " +
                "to return to your real data."
            )
        }
        #endif
    }

    @ViewBuilder
    private var redownloadRow: some View {
        if isResetArmed {
            LabeledContent {
                Button("Cancel", action: clearPendingResetRequest)
            } label: {
                Text("Your notebook will re-download when you next open the app.")
            }
        } else if !isSyncEnabled {
            Text(DatabaseErrorCoordinator.redownloadNeedsSyncMessage)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Button("Re-download from iCloud…") { showingResetConfirmation = true }
                .foregroundStyle(.red)
        }
    }

    #if DEBUG
    /// Developer diagnostic, never shown in a release build.
    @ViewBuilder
    private var inMemoryRow: some View {
        if isInMemoryArmed {
            LabeledContent {
                Button("Cancel") { isInMemoryArmed = false }
            } label: {
                Text("The next launch will run without saving.")
            }
        } else {
            Button("Use In-Memory Store on Next Launch (Debug)") {
                showingInMemoryConfirmation = true
            }
        }
    }
    #endif

    /// How to quit and reopen, in this platform's words (no ⌘Q on iPhone or iPad).
    private var relaunchInstructions: String {
        #if os(macOS)
        "Quit Cosmic Daybook (⌘Q) and open it again. The download starts on its own."
        #else
        "Close Cosmic Daybook (swipe it away in the app switcher) and open it again. "
            + "The download starts on its own."
        #endif
    }

    private func clearPendingResetRequest() {
        let defaults = UserDefaults.standard
        let armedAt = defaults.string(forKey: UserDefaultsKeys.resetLocalCacheArmedAt) ?? "unknown"
        let source = defaults.string(forKey: UserDefaultsKeys.resetLocalCacheArmedSource) ?? "unknown"
        isResetArmed = false
        CoreDataStack.clearLocalCacheResetRequest(in: defaults)
        Self.logger.info(
            "Cancelled local cache reset. source=\(source, privacy: .public), armedAt=\(armedAt, privacy: .public)"
        )
    }
}
