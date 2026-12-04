import OSLog
import SwiftUI
import UniformTypeIdentifiers

// Sync and backup's file plumbing: choosing the backup folder, moving
// backups out of an unsafe one, the iOS file exporter for a backup the
// folder couldn't take, and the restore's alert.

extension SyncBackupForm {

    func withFileHandling<Content: View>(_ content: Content) -> some View {
        withFolderAlerts(content)
            .fileImporter(
                isPresented: $showingFolderImporter,
                allowedContentTypes: [.folder],
                allowsMultipleSelection: false
            ) { result in
                folderChosen(result)
            }
            .fileExporter(
                isPresented: $showingExporter,
                document: viewModel.exportFileURL.map { BackupPackageDocument(fileURL: $0) },
                contentTypes: [UTType(exportedAs: "com.cosmic-daybook.backup")],
                defaultFilename: viewModel.exportFileURL?.deletingPathExtension().lastPathComponent
                    ?? viewModel.defaultBackupFilename(),
                onCompletion: { viewModel.fileExporterFinished($0) },
                // So the temporary file goes when the guide cancels, too.
                onCancellation: { viewModel.fileExporterFinished(.failure(CocoaError(.userCancelled))) }
            )
            #if os(iOS)
            // `performExport` hands over the file this way when the backup folder
            // can't be written (macOS shows its own Save panel instead).
            .onChange(of: viewModel.exportFileURL) { _, url in
                showingExporter = url != nil
            }
            #endif
            // A restore that failed (the sheet has its own while it shows).
            .alert(viewModel.importErrorTitle, isPresented: Binding(
                get: { viewModel.importError != nil && !showingRestoreSheet },
                set: { if !$0 { viewModel.importError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                if let error = viewModel.importError {
                    Text(error)
                }
            }
    }

    /// The backup folder's messages, and the offer to move backups out of an unsafe one.
    private func withFolderAlerts<Content: View>(_ content: Content) -> some View {
        content
            .alert(
                folderMessage?.title ?? "",
                isPresented: Binding(
                    get: { folderMessage != nil },
                    set: { if !$0 { folderMessage = nil } }
                ),
                presenting: folderMessage
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { message in
                Text(message.text)
            }
            .alert(
                "Move backups out of this folder?",
                isPresented: Binding(
                    get: { migrationPrompt != nil },
                    set: { if !$0 { migrationPrompt = nil } }
                ),
                presenting: migrationPrompt
            ) { prompt in
                Button("Move to iCloud Drive") {
                    Task {
                        let result = await BackupFolderMigration
                            .moveBackupsToManagedFolder(from: prompt.suspiciousFolder)
                        handleMigrationResult(result, expected: prompt.fileCount)
                    }
                }
                Button("Keep Using This Folder", role: .cancel) {
                    BackupFolderMigration.dismiss()
                }
            } message: { prompt in
                Text(migrationMessage(for: prompt))
            }
    }

    private func folderChosen(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { return }
            _ = url.startAccessingSecurityScopedResource()
            do {
                try BackupDestination.setDefaultFolder(url)
            } catch let rejection as BackupDestination.FolderRejection {
                Self.logger.notice("Backup folder refused: \(String(describing: rejection), privacy: .public)")
                folderMessage = FolderMessage(title: "Can't Use That Folder", text: rejection.errorDescription ?? "")
            } catch {
                Self.logger.warning("Failed to set default backup folder: \(error, privacy: .public)")
                folderMessage = FolderMessage(
                    title: "Can't Use That Folder",
                    text: "Couldn't use that folder for backups. Choose it again, or pick another one."
                )
            }
            viewModel.loadDefaultFolderName()
        } catch {
            Self.logger.warning("Failed to get folder URL: \(error, privacy: .public)")
            folderMessage = FolderMessage(
                title: "Can't Use That Folder",
                text: "Couldn't open the folder you chose. Choose it again and try once more."
            )
        }
    }

    private func migrationMessage(for prompt: BackupFolderMigration.Prompt) -> String {
        let folder = prompt.suspiciousFolder.lastPathComponent
        let count = prompt.fileCount
        if count == 0 {
            return "Backups are set to save in a folder that isn't safe for them (“\(folder)”). " +
                   "Save them in iCloud Drive › Cosmic Daybook › Backups instead?"
        }
        let them = count == 1 ? "Your backup is" : "Your \(count) backups are"
        return "\(them) in a folder that isn't safe for them (“\(folder)”). " +
               "Move \(count == 1 ? "it" : "them") to iCloud Drive › Cosmic Daybook › Backups?"
    }

    private func handleMigrationResult(_ result: BackupFolderMigration.MoveResult, expected: Int) {
        // The files that wouldn't copy stay where they were (logged by the move).
        let title = "Backup Folder"
        switch result {
        case .moved(0, _) where expected > 0:
            folderMessage = FolderMessage(
                title: title,
                text: "Couldn't move the backups. They're still in the old folder. New backups will go to iCloud Drive."
            )
        case .moved(let count, _) where count < expected:
            folderMessage = FolderMessage(
                title: title,
                text: "Moved \(count) of \(expected) backups to iCloud Drive. The rest couldn't be moved "
                    + "and are still in the old folder."
            )
        case .moved(let count, _):
            let noun = count == 1 ? "backup" : "backups"
            folderMessage = FolderMessage(title: title, text: "Moved \(count) \(noun) to iCloud Drive.")
        case .nothingToMove:
            folderMessage = FolderMessage(title: title, text: "New backups will go to iCloud Drive.")
        case .failed(let error):
            Self.logger.error("Moving backups failed: \(String(describing: error), privacy: .public)")
            folderMessage = FolderMessage(
                title: title, text: "Couldn't move the backups. They're still in the old folder."
            )
        }
        viewModel.loadDefaultFolderName()
    }
}
