import CloudKit
import SwiftUI

#if os(macOS)
import AppKit
#endif

// Sync and backup's three sections: the status line, iCloud and Backups.

extension SyncBackupForm {

    // MARK: - Status

    var statusSection: some View {
        Section {
            SyncBackupStatusRow(status: status, onAction: perform)
                .settingsAnchor(.iCloud)
            if isSampleClassroom {
                Text("Backup and restore use your own class, not Sample Class.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    var status: SyncBackupStatus {
        SyncBackupStatus.make(statusInputs)
    }

    private var statusInputs: SyncBackupStatus.Inputs {
        let health = syncService.syncHealth
        let storeHealth = syncService.storeHealth
        let quota = CKError.Code.quotaExceeded.rawValue
        let couldNotStart = !(UserDefaults.standard.string(forKey: UserDefaultsKeys.lastStoreErrorDescription) ?? "")
            .isEmpty
        return SyncBackupStatus.Inputs(
            syncSwitchOn: isCloudKitEnabled,
            syncRunning: isCloudKitActive,
            health: health,
            isNetworkAvailable: syncService.isNetworkAvailable,
            isSignedOut: syncService.isNetworkAvailable && syncService.isICloudSignedOut,
            iCloudFull: storeHealth.outstandingFailures.contains { $0.cause == .serverRefusal(ckCode: quota) },
            syncStopped: syncService.mirroringDelegateFailed,
            warningMessage: health == .warning ? storeHealth.mostSevereFailure?.message : nil,
            syncCouldNotStart: couldNotStart,
            lastSync: syncService.lastSuccessfulSync,
            backupProgress: viewModel.backupProgress,
            // Reading a backup inside the restore sheet isn't a restore yet.
            restoreProgress: showingRestoreSheet ? 0 : viewModel.importProgress,
            lastBackup: viewModel.lastBackupDate,
            backupFailure: viewModel.backupFailure,
            automaticBackupsFailingSince: dependencies.autoBackupManager.automaticBackupsOn
                ? dependencies.autoBackupManager.automaticBackupFailingSince : nil,
            backupWarning: viewModel.backupWarning
        )
    }

    private func perform(_ action: SyncBackupStatus.Action) {
        switch action {
        case .backUp, .retryBackup:
            backUpNow()
        case .retrySync:
            Task { _ = await syncService.syncNow() }
        }
    }

    func backUpNow() {
        Task { await viewModel.performExport(viewContext: viewContext) }
    }

    // MARK: - iCloud

    var iCloudSection: some View {
        Section {
            Toggle("Sync with iCloud", isOn: syncToggle)
            if isCloudKitActive {
                syncNowRow
            }
        } header: {
            Text("iCloud")
        } footer: {
            Text("Keeps this notebook the same on your Mac, iPad and iPhone.")
        }
    }

    @ViewBuilder
    private var syncNowRow: some View {
        #if os(macOS)
        LabeledContent("Status") {
            HStack {
                Text(syncStatusWord)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Button("Sync Now") { Task { _ = await syncService.syncNow() } }
                    .disabled(syncService.isSyncing)
            }
        }
        #else
        Button("Sync Now") { Task { _ = await syncService.syncNow() } }
            .disabled(syncService.isSyncing)
        #endif
    }

    /// The iCloud row's short word for what sync is doing.
    private var syncStatusWord: String {
        if syncService.isSyncing { return "Syncing…" }
        switch syncService.syncHealth {
        case .offline: return "Offline"
        case .error: return "Stopped"
        case .warning: return "Behind"
        case .unknown: return "Checking…"
        case .syncing: return "Syncing…"
        case .healthy:
            if syncService.mirroringDelegateFailed { return "Stopped" }
            let waiting = syncService.pendingLocalChanges
            if waiting > 0 { return waiting == 1 ? "1 change to send" : "\(waiting) changes to send" }
            return "Up to date"
        }
    }

    /// Turning sync on applies at once, unless the notebook was restored with
    /// sync off; turning it off asks first.
    private var syncToggle: Binding<Bool> {
        Binding(
            get: { isCloudKitEnabled },
            set: { newValue in
                if newValue {
                    switch RestoredWithSyncOff.turningSyncOn(in: .standard) {
                    case .now: isCloudKitEnabled = true
                    case .askFirst: showingRestoredTurnOnQuestion = true
                    }
                } else {
                    showingTurnOffConfirmation = true
                }
            }
        )
    }

    // MARK: - Backups

    var backupsSection: some View {
        Section {
            backUpNowRow
            Toggle("Back up automatically", isOn: $autoBackupEnabled)
            backupFolderRow
            restoreRow
        } header: {
            Text("Backups")
        } footer: {
            Text("A backup is a copy you can go back to. Lesson files and PDFs aren't included.")
        }
        .settingsAnchor(.backups)
    }

    @ViewBuilder
    private var backUpNowRow: some View {
        #if os(macOS)
        LabeledContent("Last backup") {
            HStack {
                Text(lastBackupText)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Button("Back Up Now", action: backUpNow)
                    .buttonStyle(.borderedProminent)
                    .disabled(isWorking)
            }
        }
        #else
        Button("Back Up Now", action: backUpNow)
            .disabled(isWorking)
        #endif
    }

    private var lastBackupText: String {
        guard let date = viewModel.lastBackupDate else { return "None yet" }
        let words = SyncBackupStatus.relative(date, now: Date())
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    @ViewBuilder
    private var backupFolderRow: some View {
        #if os(macOS)
        LabeledContent("Backup folder") {
            HStack {
                Text(viewModel.defaultFolderName)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Menu("Change…") { folderMenuItems }
                    .fixedSize()
            }
        }
        #else
        Menu {
            folderMenuItems
        } label: {
            // A menu tints its label; the row reads as a setting, not a link.
            HStack {
                Text("Backup folder")
                    .foregroundStyle(Color.primary)
                Spacer()
                Text(viewModel.defaultFolderName)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .tint(.primary)
        #endif
    }

    @ViewBuilder
    private var folderMenuItems: some View {
        Button("Choose Another Folder…") { showingFolderImporter = true }
        #if os(macOS)
        Button("Show in Finder") {
            if let url = BackupDestination.resolveDefaultFolder() {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        }
        #endif
        if BackupDestination.resolveBookmarkedFolder() != nil {
            Divider()
            Button("Reset to iCloud Drive") {
                BackupDestination.clearDefaultFolder()
                viewModel.loadDefaultFolderName()
            }
        }
    }

    @ViewBuilder
    private var restoreRow: some View {
        #if os(macOS)
        LabeledContent("Restore") {
            Button("Restore from a Backup…") { showingRestoreSheet = true }
                .disabled(isWorking)
        }
        #else
        Button("Restore from a Backup…") { showingRestoreSheet = true }
            .disabled(isWorking)
        #endif
    }
}
