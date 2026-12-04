import CloudKit
import CoreData
import OSLog
import SwiftUI
import UniformTypeIdentifiers

/// Settings › Sync and backup: one grouped form. A status line, iCloud,
/// Backups, then one link to everything rare (`SyncBackupAdvancedView`).
/// The status line is the only place on it a problem shows (`SyncBackupStatus`).
struct SyncBackupPane: View {
    /// The card a search (or a status row) asked for; one under Advanced
    /// opens that screen first.
    var focus: SettingsCopy.Group?
    /// Whether a card under Advanced opens that screen at once: on iPhone,
    /// where the guide tapped the search result. Beside the sidebar, where
    /// search runs as the guide types, the Advanced row is outlined instead
    /// and opens at the card when tapped.
    var opensAdvancedForFocus = false

    @Environment(\.dependencies) private var dependencies
    @Environment(\.notebookDependencies) private var notebookDependencies
    /// Made once, from the guide's own notebook's dependencies, when the page
    /// first appears; the environment isn't readable in `init`. Backup and
    /// restore always act on the guide's own notebook, as the menu's do.
    @State private var viewModel: SettingsViewModel?

    var body: some View {
        if let viewModel {
            SyncBackupForm(viewModel: viewModel, focus: focus, opensAdvancedForFocus: opensAdvancedForFocus)
        } else {
            Color.clear
                .onAppear { viewModel = SettingsViewModel(dependencies: notebookDependencies ?? dependencies) }
        }
    }
}

/// The form itself, once its view model is made.
struct SyncBackupForm: View {
    static let logger = Logger.settings

    @Bindable var viewModel: SettingsViewModel
    var focus: SettingsCopy.Group?
    var opensAdvancedForFocus = false

    @Environment(\.dependencies) var dependencies
    @Environment(\.notebookDependencies) private var notebookDependencies
    @Environment(\.isSampleClassroom) var isSampleClassroom

    @AppStorage(UserDefaultsKeys.enableCloudKitSync) var isCloudKitEnabled = true
    /// Written by the launch that opened the store.
    @AppStorage(UserDefaultsKeys.cloudKitActive) var isCloudKitActive = false
    @AppStorage(UserDefaultsKeys.autoBackupEnabled) var autoBackupEnabled = true

    @State var showingTurnOffConfirmation = false
    /// Asks before turning sync on after a restore with sync off (`RestoredWithSyncOff`).
    @State var showingRestoredTurnOnQuestion = false
    @State var showingRestoreSheet = false
    @State var showingFolderImporter = false
    @State var showingExporter = false
    @State var folderMessage: FolderMessage?
    @State var migrationPrompt: BackupFolderMigration.Prompt?
    /// Search asked for a card under Advanced: pushed, then scrolled to it.
    @State private var advancedFocus: SettingsCopy.Group?
    @State private var showingAdvancedForSearch = false
    #if os(macOS)
    @State private var isDropTargeted = false
    #endif

    var syncService: CloudKitSyncStatusService { dependencies.cloudKitSyncStatusService }
    /// The guide's own notebook (see `SyncBackupPane`).
    var notebook: AppDependencies { notebookDependencies ?? dependencies }
    var viewContext: NSManagedObjectContext { notebook.coreDataStack.viewContext }

    var isWorking: Bool {
        (viewModel.backupProgress > 0 && viewModel.backupProgress < 1.0)
            || (viewModel.importProgress > 0 && viewModel.importProgress < 1.0)
    }

    /// The anchor the form scrolls to: a card on this page, or for one under
    /// Advanced, the row that opens it.
    private var pageFocus: String? {
        guard let focus else { return nil }
        return focus.isInSyncBackupAdvanced ? Self.advancedRowAnchor : focus.anchorID
    }

    /// The Advanced and troubleshooting row's search anchor.
    static let advancedRowAnchor = "settings.syncBackup.advanced"

    /// The card under Advanced a search is on, which the Advanced row opens at.
    private var focusUnderAdvanced: SettingsCopy.Group? {
        focus.flatMap { $0.isInSyncBackupAdvanced ? $0 : nil }
    }

    var body: some View {
        withFileHandling(page)
            .sheet(isPresented: $showingRestoreSheet, onDismiss: restoreSheetDismissed) {
                RestoreSheet(viewModel: viewModel, viewContext: viewContext) {
                    showingRestoreSheet = false
                }
            }
            .sheet(item: $viewModel.operationSummary) { summary in
                BackupSummaryView(summary: summary)
            }
    }

    private var page: some View {
        SettingsAnchorScroller(focus: pageFocus) {
            Form {
                statusSection
                iCloudSection
                backupsSection
                Section {
                    NavigationLink("Advanced and troubleshooting") {
                        SyncBackupAdvancedView(focus: focusUnderAdvanced)
                    }
                    .settingsAnchor(Self.advancedRowAnchor)
                }
            }
            .formStyle(.grouped)
        }
        .navigationDestination(isPresented: $showingAdvancedForSearch) {
            SyncBackupAdvancedView(focus: advancedFocus)
        }
        .task(id: focus) {
            // A card under Advanced: open it there, once the page has settled.
            guard opensAdvancedForFocus, let focus, focus.isInSyncBackupAdvanced else { return }
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            advancedFocus = focus
            showingAdvancedForSearch = true
        }
        .onAppear {
            viewModel.loadDefaultFolderName()
            if migrationPrompt == nil {
                migrationPrompt = BackupFolderMigration.pendingPrompt()
            }
        }
        .onChange(of: autoBackupEnabled) { rescheduleTimedBackups() }
        #if os(macOS)
        // Drag a backup file in from Finder: the restore sheet opens at its second step.
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, !isWorking else { return false }
            Task {
                await viewModel.previewImportedURL(viewContext: viewContext, url: url)
                if viewModel.restorePreviewData != nil { showingRestoreSheet = true }
            }
            return true
        } isTargeted: { targeted in
            isDropTargeted = targeted
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: UIConstants.CornerRadius.large, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        #endif
        .confirmationDialog(
            "Turn off iCloud sync?",
            isPresented: $showingTurnOffConfirmation,
            titleVisibility: .visible
        ) {
            Button("Turn Off Sync", role: .destructive) {
                isCloudKitEnabled = false
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text(
                "When you quit and reopen Cosmic Daybook, this device stops syncing. Your notebook stays "
                + "here, but changes you make won't reach your other devices or your assistant, and "
                + "theirs won't reach you, until you turn sync back on."
            )
        }
        .restoredWithSyncOffQuestion(isPresented: $showingRestoredTurnOnQuestion)
    }

    /// The sheet has gone: runs the restore its Restore asked for, else
    /// forgets the backup it was showing.
    private func restoreSheetDismissed() {
        Task {
            await viewModel.restorePreviewDismissed(viewContext: viewContext)
            viewModel.clearRestoreChoice()
        }
    }

    /// The timer reads the switches only when it arms, so restart it from
    /// the new values.
    func rescheduleTimedBackups() {
        dependencies.autoBackupManager.startScheduledBackups(viewContext: dependencies.viewContext)
    }

    /// A message about the backup folder, shown in an alert.
    struct FolderMessage: Identifiable {
        let id = UUID()
        let title: String
        let text: String
    }
}

// The `#Preview` closure is expanded and type-checked in every compiler job
// for the module; a private view is checked once, in this file's job.
private struct SyncBackupPanePreview: View {
    var body: some View {
        NavigationStack {
            SyncBackupPane()
        }
        .previewEnvironment()
    }
}

#Preview {
    SyncBackupPanePreview()
}
