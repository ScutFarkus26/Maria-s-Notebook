import SwiftUI

/// Settings › Sync and backup › Advanced and troubleshooting: everything a
/// guide rarely needs, one plain grouped form. Sync details and history, the
/// backup schedule, moving settings to another device, the library check and
/// the repairs.
struct SyncBackupAdvancedView: View {
    /// The card a search asked for, scrolled to and outlined.
    var focus: SettingsCopy.Group?

    @Environment(\.dependencies) private var dependencies
    @AppStorage(UserDefaultsKeys.autoBackupEnabled) private var autoBackupEnabled = true
    @AppStorage(UserDefaultsKeys.autoBackupScheduledEnabled) private var timedBackupsEnabled = false
    // Defaults match AutoBackupManager's.
    @AppStorage(UserDefaultsKeys.autoBackupIntervalHours) private var timedBackupHours = 4
    @AppStorage(UserDefaultsKeys.autoBackupRetentionCount) private var autoBackupRetention = 10
    @AppStorage(UserDefaultsKeys.backupIncludesNotePhotos) private var backupIncludesNotePhotos = true

    private var logger: SyncEventLogger { SyncEventLogger.shared }

    var body: some View {
        SettingsAnchorScroller(focus: focus?.anchorID) {
            Form {
                syncSection
                scheduleSection
                Section {
                    NavigationLink("Move settings to another device") {
                        SettingsTransferView()
                    }
                    .settingsAnchor(.settingsTransfer)
                    NavigationLink("Library check") {
                        LibraryCheckView()
                    }
                    .settingsAnchor(.libraryCheck)
                }
                RepairsSection()
            }
            .formStyle(.grouped)
        }
        .navigationTitle("Advanced")
        .inlineNavigationTitle()
        // The timer reads these only when it arms, so restart it from the new values.
        .onChange(of: timedBackupsEnabled) { rescheduleTimedBackups() }
        .onChange(of: timedBackupHours) { rescheduleTimedBackups() }
    }

    // MARK: - Sync

    private var syncSection: some View {
        Section("Sync") {
            NavigationLink("Sync details") {
                SyncDetailsView()
            }
            .settingsAnchor(.syncHistory)
            NavigationLink {
                SyncHistoryLogView(logger: logger)
            } label: {
                LabeledContent("Sync history", value: historyValue)
                    .monospacedDigit()
            }
        }
    }

    /// "No problems", or how many of the logged events went wrong.
    private var historyValue: String {
        let problems = logger.events.filter { $0.status == "error" }.count
        switch problems {
        case 0: return "No problems"
        case 1: return "1 problem"
        default: return "\(problems) problems"
        }
    }

    // MARK: - Backup schedule

    private var scheduleSection: some View {
        Section {
            Toggle(timedBackupLabel, isOn: $timedBackupsEnabled)
                .monospacedDigit()
                .disabled(!autoBackupEnabled)
                .settingsAnchor(.backupSchedule)
            if timedBackupsEnabled && autoBackupEnabled {
                Picker("Every", selection: $timedBackupHours) {
                    ForEach(Self.choices(Self.hourChoices, keeping: timedBackupHours), id: \.self) { hours in
                        Text(hours == 1 ? "Hour" : "\(hours) hours").tag(hours)
                    }
                }
                .monospacedDigit()
            }
            Picker("Keep", selection: $autoBackupRetention) {
                ForEach(Self.choices(Self.keepChoices, keeping: autoBackupRetention), id: \.self) { count in
                    Text(count == 1 ? "Last backup" : "Last \(count) backups").tag(count)
                }
            }
            .monospacedDigit()
            .disabled(!autoBackupEnabled)
            // Every backup, manual or automatic, follows this.
            Toggle("Include note photos", isOn: $backupIncludesNotePhotos)
        } header: {
            Text("Backup schedule")
        } footer: {
            Text(scheduleFooter)
        }
    }

    private var timedBackupLabel: String {
        timedBackupHours == 1 ? "Also back up every hour" : "Also back up every \(timedBackupHours) hours"
    }

    private var scheduleFooter: String {
        guard autoBackupEnabled else {
            return "Back up automatically is off, so only Back Up Now makes backups. Photos make each backup larger."
        }
        #if os(macOS)
        return "Automatic backups already run when you quit the app. Photos make each backup larger."
        #else
        return "Automatic backups already run when you leave the app. Photos make each backup larger."
        #endif
    }

    private static let hourChoices = [1, 2, 3, 4, 6, 8, 12, 24]
    private static let keepChoices = [1, 3, 5, 10, 15, 20, 30, 50]

    /// The usual choices, plus the one saved now if it isn't among them.
    static func choices(_ usual: [Int], keeping current: Int) -> [Int] {
        usual.contains(current) ? usual : (usual + [current]).sorted()
    }

    private func rescheduleTimedBackups() {
        dependencies.autoBackupManager.startScheduledBackups(viewContext: dependencies.viewContext)
    }
}

/// Advanced › Library check: the same checks as the `data_checks` tool's
/// library check, run when asked (`LibraryCheckCard`).
private struct LibraryCheckView: View {
    var body: some View {
        ScrollView {
            LibraryCheckCard()
                .padding()
        }
        .navigationTitle("Library check")
        .inlineNavigationTitle()
    }
}
