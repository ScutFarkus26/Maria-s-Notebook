import Foundation
import SwiftUI
import CoreData
import UniformTypeIdentifiers
import OSLog

#if os(macOS)
import AppKit
#endif

/// What a finished backup or restore says in the banner above the backup
/// cards, and whether it reads as done, merely noted, or gone wrong.
struct BackupResultNote: Equatable {
    enum Tone { case success, neutral, failure }
    let text: String
    let tone: Tone
}

@Observable @MainActor
final class SettingsViewModel {
    private static let logger = Logger.settings

    // MARK: - UI State
    var restoreMode: BackupService.RestoreMode = .merge
    var backupProgress: Double = 0
    var backupMessage: String = ""
    var importProgress: Double = 0
    var importMessage: String = ""
    var resultSummary: BackupResultNote?
    var operationSummary: BackupOperationSummary?
    var restorePreviewData: RestorePreview?
    /// The chosen backup's preview for each way it can come back, read once
    /// (`previewImportedURL`); `restorePreviewData` is the one for `restoreMode`.
    var restorePreviews: [BackupService.RestoreMode: RestorePreview] = [:]
    /// Why the last Back Up Now didn't work, in plain words, for the status
    /// line (its Try Again backs up again); nil once a backup starts or works.
    var backupFailure: String?
    /// The grey line under "Backed up just now" when the backup just saved
    /// may be missing some of the notebook (a first download under way).
    var backupWarning: String?
    var defaultFolderName: String = ""
    /// A finished backup in the temporary folder, for the iOS file exporter
    /// when the backup folder couldn't take it: the exporter copies the file,
    /// never reading it into memory. Removed once the exporter is done.
    var exportFileURL: URL?
    /// The notes of the backup at `exportFileURL`, kept until the file
    /// exporter has saved it (`fileExporterFinished`).
    var pendingExportNotes: [String] = []
    /// The message of the backup or restore alert, and its title.
    var importError: String?
    var importErrorTitle = "Couldn't Restore"
    var estimatedBackupSize: Int64?

    // Internal
    /// The notebook backups are made of and restored into: the guide's own
    /// (`DataManagementGrid` makes this view model with it).
    let dependencies: AppDependencies
    var coordinator: BackupCoordinator { dependencies.backupCoordinator }
    @ObservationIgnored private var pendingImportURL: URL?
    /// Restore Now was pressed on the preview: the restore starts once the
    /// sheet has gone (`restorePreviewDismissed`).
    @ObservationIgnored private var restoreConfirmed = false
    
    // MARK: - Initialization
    
    init(dependencies: AppDependencies) {
        self.dependencies = dependencies
    }

    // MARK: - Last Backup Date

    /// The time is the shared `LastBackupStamp`'s, so a view reading it here
    /// is told when any screen stamps a backup, not only this model.
    var lastBackupDate: Date? { LastBackupStamp.shared.date }
    func setLastBackupNow() { LastBackupStamp.shared.setNow() }

    // MARK: - Helpers
    func defaultBackupFilename() -> String {
        "CosmicDaybook_DataBackup_\(DateFormatters.backupFilename.string(from: Date()))"
    }

    func loadDefaultFolderName() {
        if let custom = BackupDestination.resolveBookmarkedFolder() {
            defaultFolderName = custom.lastPathComponent
        } else {
            defaultFolderName = BackupFolderStorage.displayLabel()
        }
    }
    
    /// Calculates estimated backup size asynchronously
    func calculateEstimatedBackupSize(viewContext: NSManagedObjectContext) {
        Task {
            estimatedBackupSize = coordinator.estimateBackupSize(viewContext: viewContext)
        }
    }

    // MARK: - Choosing a Backup

    /// The automatic backups the restore sheet lists, newest first.
    func automaticBackups() -> [URL] {
        BackupVerification.automaticBackups()
    }

    /// A backup chosen in the restore sheet: brought down from iCloud first
    /// when it's another device's that isn't on this one yet, then read for
    /// the sheet's second step. Nothing is restored until that step's Restore.
    func previewBackupFile(viewContext: NSManagedObjectContext, url: URL) async {
        guard let local = await downloadedBackup(url) else {
            importErrorTitle = "Couldn't Download the Backup"
            importError = "This backup is still in iCloud and couldn't be downloaded to this " +
                "device. Check that it's online, then try again."
            return
        }
        await previewImportedURL(viewContext: viewContext, url: local)
    }

    /// The way the chosen backup should come back changed in the sheet.
    func chooseRestoreMode(_ mode: BackupService.RestoreMode) {
        restoreMode = mode
        if let preview = restorePreviews[mode] { restorePreviewData = preview }
    }

    /// Back from the sheet's second step to its list: nothing chosen.
    func clearRestoreChoice() {
        restorePreviewData = nil
        restorePreviews = [:]
        pendingImportURL = nil
    }

    /// How long a chosen backup may take to download: a backup with photos
    /// can be large.
    private static let backupDownloadTimeout: Duration = .seconds(300)

    /// `url` with its bytes on this device, downloading them from iCloud first
    /// (the card's progress bar says so); nil when that failed.
    private func downloadedBackup(_ url: URL) async -> URL? {
        guard UbiquitousFile.needsDownload(url) else { return url }
        importProgress = 0.05
        importMessage = "Downloading the backup from iCloud…"
        defer { importProgress = 0; importMessage = "" }
        return await UbiquitousFile.ensureLocal(url, timeout: Self.backupDownloadTimeout)
    }

    // MARK: - Import / Preview
    func previewImportedURL(viewContext: NSManagedObjectContext, url: URL) async {
        // Said before the preview, so the guide isn't asked to confirm a
        // restore that would be refused (`BackupCoordinator.importBackup`
        // refuses it too).
        if let reason = BackupRestoreGate.blocker(in: viewContext) {
            resultSummary = nil
            importErrorTitle = "Can't Restore"
            importError = reason
            return
        }
        let needsAccess = url.startAccessingSecurityScopedResource()
        defer { if needsAccess { url.stopAccessingSecurityScopedResource() } }
        // A preview that failed part-way left the card's progress bar up.
        defer { importProgress = 0; importMessage = "" }
        do {
            importProgress = 0
            importMessage = "Reading file…"
            resultSummary = nil
            // Coordinator accepts only the current backup format for manual
            // restore. Both ways are read at once: the sheet asks which after.
            let previews = try await coordinator.previewImport(
                viewContext: viewContext,
                from: url,
                modes: BackupService.RestoreMode.allCases
            ) { [weak self] p, m in
                self?.importProgress = p
                self?.importMessage = m
            }
            restoreConfirmed = false
            restorePreviews = previews
            restorePreviewData = previews[restoreMode]
            pendingImportURL = url
        } catch {
            showRestoreFailure(error, operation: "read the backup file")
        }
    }

    /// Restore Now on the preview: closes the sheet. The restore starts once
    /// it has gone, so its progress shows on the Backups card and a failure's
    /// alert isn't hidden behind the sheet.
    func confirmRestore() {
        restoreConfirmed = true
        restorePreviewData = nil
    }

    /// The preview sheet has gone: runs the restore Restore Now asked for.
    /// Closed any other way (Cancel, a swipe), nothing is restored.
    func restorePreviewDismissed(viewContext: NSManagedObjectContext) async {
        guard restoreConfirmed else {
            pendingImportURL = nil
            return
        }
        restoreConfirmed = false
        await performImportConfirmed(viewContext: viewContext)
    }

    func performImportConfirmed(viewContext: NSManagedObjectContext) async {
        guard let url = pendingImportURL else { return }
        let needsAccess = url.startAccessingSecurityScopedResource()
        defer { if needsAccess { url.stopAccessingSecurityScopedResource() } }
        // However it ends: a restore that failed part-way left the card's
        // progress bar up, and Import and Restore off, until a relaunch.
        defer { importProgress = 0; importMessage = "" }
        let lastBackupBeforeRestore = lastBackupDate
        do {
            importProgress = 0
            importMessage = "Starting…"
            resultSummary = nil
            let summary = try await coordinator.importBackup(
                viewContext: viewContext,
                from: url,
                mode: restoreMode
            ) { [weak self] p, m in
                self?.importProgress = p
                self?.importMessage = m
            }
            restorePreviewData = nil
            restorePreviews = [:]
            pendingImportURL = nil
            importError = nil
            LastBackupStamp.shared.keep(atLeast: lastBackupBeforeRestore)
            resultSummary = BackupResultNote(text: "Restore complete.", tone: .success)
            operationSummary = BackupOperationSummary(
                kind: .import,
                fileName: summary.fileName,
                formatVersion: summary.formatVersion,
                encryptUsed: summary.encryptUsed,
                createdAt: summary.createdAt,
                entityCounts: summary.entityCounts,
                warnings: summary.warnings,
                notes: summary.notes
            )
        } catch {
            showRestoreFailure(error, operation: "restore your backup")
        }
    }

    // MARK: - Error Handling Helpers

    /// A backup that didn't work: a plain reason for the status line, with
    /// the raw error in the log.
    func showBackupFailure(_ error: Error, operation: String) {
        let raw = String(describing: error)
        Self.logger.error("Backup failed (\(operation, privacy: .public)): \(raw, privacy: .public)")
        backupFailure = AppErrorMessages.backupMessage(for: error, operation: operation)
        ProblemReport.record("backup", backupFailure ?? "Couldn't back up", detail: raw)
    }

    /// The restore alert: a plain message, with the raw error in the log.
    func showRestoreFailure(_ error: Error, operation: String) {
        let raw = String(describing: error)
        Self.logger.error("Restore failed (\(operation, privacy: .public)): \(raw, privacy: .public)")
        importErrorTitle = "Couldn't Restore"
        importError = AppErrorMessages.backupMessage(for: error, operation: operation)
        ProblemReport.record("restore", importError ?? "Couldn't restore", detail: raw)
    }

    func safeRemoveItem(at url: URL, context: String = #function) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch let error as NSError where
            (error.domain == NSPOSIXErrorDomain && error.code == 2) ||
            (error.domain == NSCocoaErrorDomain && error.code == NSFileNoSuchFileError) {
            // File already gone — nothing to clean up.
        } catch {
            Self.logger.warning(
                "Failed to remove item at \(url.lastPathComponent, privacy: .public): \(error, privacy: .public)"
            )
        }
    }
}
