import CoreData
import SwiftUI
import UniformTypeIdentifiers

#if os(macOS)
import AppKit
#endif

/// Settings › Sync and backup › Restore from a Backup…: two steps in one sheet.
/// First the backup (the automatic ones, newest first, or a file), then how it
/// should come back, with what the restore would change. Nothing changes until
/// Restore; the restore itself runs once the sheet has gone
/// (`SettingsViewModel.restorePreviewDismissed`), so its progress shows on the
/// page's status line and a failure's alert isn't hidden behind the sheet.
struct RestoreSheet: View {
    @Bindable var viewModel: SettingsViewModel
    let viewContext: NSManagedObjectContext
    /// Closes the sheet.
    let onDone: () -> Void

    @State private var backups: [URL] = []
    @State private var showAll = false
    @State private var showingFileImporter = false
    @State private var showingReplaceConfirmation = false
    /// When the chosen automatic backup was made, until its preview says.
    @State private var chosenDate: Date?

    /// How many automatic backups show before Show All.
    private static let shownBackups = 3

    private var isReading: Bool { viewModel.importProgress > 0 && viewModel.importProgress < 1 }

    var body: some View {
        NavigationStack {
            Group {
                if let preview = viewModel.restorePreviews[viewModel.restoreMode] {
                    RestoreChoiceForm(
                        viewModel: viewModel,
                        preview: preview,
                        backupDate: preview.backupCreatedAt ?? chosenDate,
                        onRestore: restoreTapped
                    )
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Back") { viewModel.clearRestoreChoice() }
                        }
                    }
                } else {
                    chooseForm
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Cancel", action: onDone)
                            }
                        }
                }
            }
            .navigationTitle("Restore")
            .inlineNavigationTitle()
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 500, minHeight: 480)
        #endif
        .onAppear { backups = viewModel.automaticBackups() }
        .fileImporter(
            isPresented: $showingFileImporter,
            allowedContentTypes: [
                UTType(exportedAs: "com.cosmic-daybook.backup"),
                UTType(filenameExtension: BackupFile.fileExtension) ?? .data,
                .data  // Fallback to allow selecting any file when iOS doesn't recognize custom UTType
            ]
        ) { result in
            switch result {
            case .success(let url):
                chosenDate = nil
                Task { await viewModel.previewImportedURL(viewContext: viewContext, url: url) }
            case .failure:
                viewModel.importErrorTitle = "Couldn't Restore"
                viewModel.importError = "Couldn't open the backup file you chose. Choose it again and try once more."
            }
        }
        .alert(viewModel.importErrorTitle, isPresented: Binding(
            get: { viewModel.importError != nil },
            set: { if !$0 { viewModel.importError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            if let error = viewModel.importError {
                Text(error)
            }
        }
        .confirmationDialog(
            "Replace your notebook?",
            isPresented: $showingReplaceConfirmation,
            titleVisibility: .visible
        ) {
            Button("Replace", role: .destructive, action: startRestore)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Everything on this device goes back to the backup. Anything made or changed since is removed.")
        }
    }

    // MARK: - Step 1: which backup

    private var chooseForm: some View {
        Form {
            Section {
                if backups.isEmpty {
                    Text("No automatic backups yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(shownList.enumerated()), id: \.element) { index, url in
                        backupRow(url, isLatest: index == 0)
                    }
                    if backups.count > Self.shownBackups && !showAll {
                        Button("Show All") { showAll = true }
                    }
                }
            } header: {
                VStack(alignment: .leading, spacing: 12) {
                    // Plain body text, not a heading: a header's own style is bold and dimmed.
                    Text("Choose the backup to go back to. Nothing changes until the next step.")
                        .textCase(nil)
                        .font(.subheadline.weight(.regular))
                        .foregroundStyle(Color.primary)
                    Text("Automatic backups")
                }
            }

            Section {
                Button("Choose a Backup File…", action: chooseFile)
                    .disabled(isReading)
            } footer: {
                Text("For a backup you saved somewhere else, such as Files or a USB drive.")
            }

            if isReading {
                Section {
                    LabeledContent(viewModel.importMessage.isEmpty ? "Reading the backup…" : viewModel.importMessage) {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var shownList: [URL] {
        showAll ? backups : Array(backups.prefix(Self.shownBackups))
    }

    private func backupRow(_ url: URL, isLatest: Bool) -> some View {
        let date = AutoBackupFolders.backupDate(of: url)
        return Button {
            chosenDate = date
            Task { await viewModel.previewBackupFile(viewContext: viewContext, url: url) }
        } label: {
            LabeledContent {
                if isLatest { Text("Latest") }
            } label: {
                Text(RestoreDateText.title(date))
                    .foregroundStyle(.primary)
                    .monospacedDigit()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isReading)
    }

    private func chooseFile() {
        #if os(macOS)
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.allowedContentTypes = [
            UTType(exportedAs: "com.cosmic-daybook.backup"),
            UTType(filenameExtension: BackupFile.fileExtension) ?? .data,
            .data  // Fallback to allow selecting any file when macOS doesn't recognize custom UTType
        ]
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                chosenDate = nil
                await viewModel.previewImportedURL(viewContext: viewContext, url: url)
            }
        }
        #else
        showingFileImporter = true
        #endif
    }

    // MARK: - Step 2: restore

    private func restoreTapped() {
        if viewModel.restoreMode == .replace {
            showingReplaceConfirmation = true
        } else {
            startRestore()
        }
    }

    private func startRestore() {
        viewModel.confirmRestore()
        onDone()
    }
}

/// How the restore sheet names a backup's time.
enum RestoreDateText {
    /// "Today, 7:02 AM", "Yesterday, 4:10 PM", "Tuesday, Dec 2, 3:45 PM".
    static func title(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return "Today, \(time)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday, \(time)"
        }
        return date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day().hour().minute())
    }

    /// "today at 7:02 AM", "yesterday at 4:10 PM", "on Dec 2 at 3:45 PM", mid-sentence.
    static func inSentence(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return "today at \(time)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "yesterday at \(time)"
        }
        return "on \(date.formatted(.dateTime.month(.abbreviated).day().year())) at \(time)"
    }
}
