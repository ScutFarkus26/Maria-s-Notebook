import SwiftUI

/// Advanced › Sync details: what sync knows right now, plain first and the
/// raw text iCloud gave under Details. The status line on Sync and backup
/// names one problem; this is where its specifics live, with the logged
/// problems the old Sync problems page and main page used to show.
struct SyncDetailsView: View {
    @Environment(\.dependencies) private var dependencies
    @AppStorage(UserDefaultsKeys.cloudKitActive) private var isCloudKitActive = false
    @AppStorage(UserDefaultsKeys.cloudKitErrorLog) private var errorLogData: Data?
    /// The newest logged problems, decoded when the log changes rather than on every redraw.
    @State private var loggedProblems: [CloudKitConfigurationService.ErrorLogEntry] = []

    private var syncService: CloudKitSyncStatusService { dependencies.cloudKitSyncStatusService }

    var body: some View {
        Form {
            Section {
                LabeledContent("Internet", value: syncService.isNetworkAvailable ? "Connected" : "Not connected")
                LabeledContent("iCloud account", value: syncService.isICloudAvailable ? "Signed in" : "Not available")
                LabeledContent("Sync on this device", value: isCloudKitActive ? "On" : "Off")
                LabeledContent("Right now", value: rightNowText)
                LabeledContent("Changes waiting to send") {
                    Text(syncService.pendingLocalChanges, format: .number)
                        .monospacedDigit()
                }
                if let lastSync = syncService.lastSuccessfulSync {
                    LabeledContent("Last synced", value: lastSync.formatted(date: .abbreviated, time: .shortened))
                }
                if let lastOperationDate = syncService.lastOperationDate {
                    LabeledContent(
                        "Last activity",
                        value: lastOperationDate.formatted(date: .abbreviated, time: .shortened)
                    )
                }
            }

            problemSection

            if let hold = syncService.shareFilingHold {
                Section("Classroom share") {
                    Text(hold.message)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !loggedProblems.isEmpty {
                Section("Logged problems") {
                    ForEach(Array(loggedProblems.enumerated()), id: \.offset) { _, log in
                        VStack(alignment: .leading, spacing: 2) {
                            LabeledContent(
                                SyncProblemCopy.title(log.category),
                                value: log.timestamp.formatted(date: .abbreviated, time: .shortened)
                            )
                            Text(SyncProblemCopy.advice(log.category))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            TechnicalDetailsDisclosure(details: SyncProblemCopy.details(log))
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Sync details")
        .inlineNavigationTitle()
        .onAppear(perform: loadLoggedProblems)
        .onChange(of: errorLogData) { loadLoggedProblems() }
    }

    /// The problem sync has now, if any: a stopped store's advice, the shown
    /// error, or what iCloud said about running behind.
    @ViewBuilder
    private var problemSection: some View {
        if syncService.mirroringDelegateFailed {
            let advice = SyncStoppedAdvice.make(health: syncService.storeHealth)
            Section(advice.title) {
                Text(advice.message)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                TechnicalDetailsDisclosure(details: advice.details)
            }
        } else if let error = syncService.lastSyncError {
            Section("Last problem") {
                Text(error)
                    .fixedSize(horizontal: false, vertical: true)
                TechnicalDetailsDisclosure(details: syncService.lastSyncErrorDetail ?? "")
            }
        } else if syncService.syncHealth == .warning, let failure = syncService.storeHealth.mostSevereFailure {
            Section("Running behind") {
                Text(failure.message)
                    .fixedSize(horizontal: false, vertical: true)
                TechnicalDetailsDisclosure(details: failure.details)
            }
        }
    }

    private func loadLoggedProblems() {
        loggedProblems = Array(CloudKitConfigurationService.getErrorLogs().suffix(5).reversed())
    }

    /// What sync is doing now, in plain words; a scheduled retry reads as "Trying again soon".
    private var rightNowText: String {
        if syncService.hasPendingRetry { return "Trying again soon" }
        if syncService.isSyncing || syncService.currentOperation != nil { return "Syncing" }
        return "Nothing in progress"
    }
}

/// Plain words for a logged sync problem (the log's own names are iCloud's).
enum SyncProblemCopy {
    /// A short name for the kind of problem.
    static func title(_ category: CloudKitConfigurationService.ErrorCategory) -> String {
        switch category {
        case .authentication: return "iCloud sign-in"
        case .network: return "Internet connection"
        case .quota: return "iCloud storage is full"
        case .conflict: return "Two devices disagreed"
        case .schema: return "The app needs an update"
        case .unknown: return "Something went wrong"
        }
    }

    /// The raw error behind a logged problem, for its Details.
    static func details(_ log: CloudKitConfigurationService.ErrorLogEntry) -> String {
        var text = log.errorMessage
        if let domain = log.errorDomain, let code = log.errorCode {
            text += " [\(domain) (\(code))]"
        }
        return text
    }

    /// What to do about a logged sync problem.
    static func advice(_ category: CloudKitConfigurationService.ErrorCategory) -> String {
        switch category {
        case .authentication: return "Check that you're signed in to iCloud in \(SystemSettingsApp.name)."
        case .network: return "Check your internet connection. Sync tries again on its own."
        case .quota: return "Free up some iCloud storage. Sync tries again on its own."
        case .conflict: return "Keep working. This usually sorts itself out on the next try."
        case .schema: return "Update Cosmic Daybook on all your devices."
        case .unknown: return "Sync tries again on its own. If it keeps happening, quit and reopen Cosmic Daybook."
        }
    }
}
