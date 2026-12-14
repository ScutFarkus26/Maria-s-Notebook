import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

// MARK: - The "Syncing from iCloud…" note (review of 2026-12-14)
//
// Build 071 kept the note up on an iPad with nothing to download: this
// device's own saves re-armed its quiet period. The fix for that (2026-12-13)
// took it down as any import finished, so on a new device the classroom
// share's small import ended it while the notebook was still downloading, and
// a long import lost it once 30 s had passed since its start. The events under
// way now hold it, per store; it goes once none does and a quiet period has
// passed; and saves with nothing under way still don't hold it.

/// The defaults these tests' services write, restored after each test.
@MainActor
private func withSavedDefaults(_ body: () async throws -> Void) async rethrows {
    let keys = [
        UserDefaultsKeys.cloudKitLastSuccessfulSyncDate,
        UserDefaultsKeys.cloudKitLastSyncError,
        UserDefaultsKeys.cloudKitLastSyncErrorDetail,
        UserDefaultsKeys.cloudKitLastSyncErrorKind,
        UserDefaultsKeys.cloudKitLastSuccessfulExportStartDate,
        UserDefaultsKeys.cloudKitLastSuccessfulImportStartByStore,
        UserDefaultsKeys.cloudKitLastSuccessfulExportStartByStore,
        UserDefaultsKeys.cloudKitErrorLog,
        UserDefaultsKeys.cloudKitLastErrorDescription,
        FirstDownloadGate.key
    ]
    let defaults = UserDefaults.standard
    let saved = keys.map { defaults.object(forKey: $0) }
    defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }
    try await body()
}

/// Polls until `condition` holds or 5 s pass; the test's own expectations then decide.
@MainActor
private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(5)
    while !condition(), ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(10))
    }
}

/// A service with a 20 ms quiet period, whose finished notebook imports wake
/// no orphan guard.
@MainActor
private func makeService() -> CloudKitSyncStatusService {
    let service = CloudKitSyncStatusService()
    service.syncedStoreResolver = { identifier in
        SyncedStore(
            identifier: identifier, notebookIdentifier: "private-store", classroomShareIdentifier: "shared-store"
        )
    }
    service.cloudImportQuietPeriod = .milliseconds(20)
    service.filingHooks.waitsForImportAfterPin = { false }
    service.filingHooks.wakeFiling = {}
    return service
}

/// An event starting, handed straight to the handlers.
@MainActor
private func begin(
    _ service: CloudKitSyncStatusService,
    _ type: NSPersistentCloudKitContainer.EventType,
    store: String,
    at start: Date = Date()
) {
    service.handleCloudKitEvent(
        type: type, isFinished: false, succeeded: false, error: nil, startDate: start, storeIdentifier: store
    )
}

/// An event finishing successfully, handed straight to the handlers.
@MainActor
private func finish(
    _ service: CloudKitSyncStatusService,
    _ type: NSPersistentCloudKitContainer.EventType,
    store: String
) {
    service.handleCloudKitEvent(
        type: type, isFinished: true, succeeded: true, error: nil, startDate: Date(), storeIdentifier: store
    )
}

extension SyncStatusTruthTests {

    @Test("The classroom share's import finishing first doesn't end the note while the notebook's is under way")
    func shareFinishingFirstKeepsNote() async throws {
        try await withSavedDefaults {
            let service = makeService()
            FirstDownloadGate.arm()
            // Through the handlers, each store's setup starts and finishes. (Setups:
            // a finished import would also start a dedup pass in the test host.)
            begin(service, .setup, store: "private-store")
            begin(service, .setup, store: "shared-store")
            #expect(service.isImportingFromCloud)
            #expect(service.cloudImportsInFlight.count == 2)
            finish(service, .setup, store: "shared-store")
            finish(service, .setup, store: "private-store")
            #expect(service.cloudImportsInFlight.isEmpty)
            #expect(service.isImportingFromCloud, "a finished setup doesn't end it: the download follows")

            // Each store's import starts, and the share's small one finishes first.
            let began = Date()
            begin(service, .import, store: "private-store", at: began)
            begin(service, .import, store: "shared-store", at: began)
            service.noteCloudImportFinished(
                type: .import, succeeded: true, startDate: began, storeIdentifier: "shared-store"
            )
            #expect(service.isImportingFromCloud)
            // Well past the quiet period, the notebook still downloading holds it.
            try await Task.sleep(for: .milliseconds(200))
            #expect(service.isImportingFromCloud)
            #expect(service.cloudImportsInFlight.keys.map(\.storeIdentifier) == ["private-store"])

            // The first-download watch may open the gate before the handler
            // sees the notebook's import end; the note goes all the same, after
            // the quiet period rather than in that frame.
            FirstDownloadGate.open()
            service.noteCloudImportFinished(
                type: .import, succeeded: true, startDate: began, storeIdentifier: "private-store"
            )
            #expect(service.cloudImportsInFlight.isEmpty)
            #expect(service.isImportingFromCloud)
            try await waitUntil { !service.isImportingFromCloud }
            #expect(!service.isImportingFromCloud)
        }
    }

    @Test("A notebook import that runs past 35 s keeps the note while its records stream in")
    func longImportKeepsNote() async throws {
        try await withSavedDefaults {
            let service = makeService()
            FirstDownloadGate.arm()
            let began = Date()
            begin(service, .import, store: "private-store", at: began)
            #expect(service.isImportingFromCloud)

            // 40 s in, with no event since it began, a remote change is still its records arriving.
            let later = began.addingTimeInterval(40)
            #expect(service.cloudImportMayBeArriving(now: later))
            let armed = service.cloudImportDebounceTask
            service.handleRemoteChange(now: later)
            #expect(service.cloudImportDebounceTask != armed)
            try await Task.sleep(for: .milliseconds(200))
            #expect(service.isImportingFromCloud, "the import under way holds it past the quiet period")

            service.noteCloudImportFinished(
                type: .import, succeeded: true, startDate: began, storeIdentifier: "private-store"
            )
            #expect(service.isImportingFromCloud)
            try await waitUntil { !service.isImportingFromCloud }
            #expect(!service.isImportingFromCloud)
            FirstDownloadGate.open()
        }
    }

    @Test("With nothing under way, this device's own saves don't hold the note up")
    func ownSavesDontHoldNote() async throws {
        try await withSavedDefaults {
            let service = makeService()
            FirstDownloadGate.arm()
            service.noteCloudImportActivity()
            #expect(service.isImportingFromCloud)

            // Just after an import finished, a remote change may be its records: it re-arms the clear.
            service.lastCloudImportFinishedAt = Date(timeIntervalSinceNow: -5)
            let armed = service.cloudImportDebounceTask
            service.handleRemoteChange()
            #expect(service.cloudImportDebounceTask != armed)

            // Two minutes on, it is this device's own save: one every 10 ms doesn't keep up a 20 ms quiet period.
            service.lastCloudImportFinishedAt = Date(timeIntervalSinceNow: -120)
            #expect(!service.cloudImportMayBeArriving())
            let deadline = ContinuousClock.now + .seconds(2)
            while service.isImportingFromCloud, ContinuousClock.now < deadline {
                service.handleRemoteChange()
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(!service.isImportingFromCloud)
            FirstDownloadGate.open()
        }
    }

    @Test("A failed import, or one hung past the hold limit, doesn't keep the note up")
    func failedOrHungImportLetsGo() async throws {
        try await withSavedDefaults {
            let service = makeService()
            FirstDownloadGate.arm()

            // A failed one's finish re-arms the clear like any other.
            let began = Date()
            service.noteCloudImportStarted(type: .import, startDate: began, storeIdentifier: "private-store")
            #expect(service.cloudImportHoldRemaining() != nil)
            service.noteCloudImportFinished(
                type: .import, succeeded: false, startDate: began, storeIdentifier: "private-store"
            )
            #expect(service.isImportingFromCloud)
            try await waitUntil { !service.isImportingFromCloud }
            #expect(!service.isImportingFromCloud)

            // One that began longer ago than the limit, and never finished, holds nothing.
            service.lastCloudImportFinishedAt = nil
            let hung = Date(timeIntervalSinceNow: -(CloudKitSyncStatusService.cloudImportHoldLimit + 60))
            service.noteCloudImportStarted(type: .import, startDate: hung, storeIdentifier: "private-store")
            #expect(service.isImportingFromCloud)
            #expect(service.cloudImportHoldRemaining() == nil)
            #expect(!service.cloudImportMayBeArriving())
            try await waitUntil { !service.isImportingFromCloud }
            #expect(!service.isImportingFromCloud)
            FirstDownloadGate.open()
        }
    }

    @Test("Events under way are kept per store and kind, safe to follow twice, temporary stores left out")
    func inFlightBookkeeping() {
        let service = makeService()
        let early = Date(timeIntervalSinceNow: -60)
        let late = Date()
        let notebookImport = CloudImportKey(storeIdentifier: "private-store", type: .import)
        func follow(
            _ type: NSPersistentCloudKitContainer.EventType, finished: Bool, at start: Date,
            store: String = "private-store"
        ) {
            service.followCloudImportInFlight(
                type: type, isFinished: finished, startDate: start, storeIdentifier: store
            )
        }

        // The same start followed twice (as it arrives, then by the handler).
        follow(.import, finished: false, at: late)
        follow(.import, finished: false, at: late)
        #expect(service.cloudImportsInFlight == [notebookImport: late])
        // An older import's finish, buffered until `configure`, leaves the newer start.
        follow(.import, finished: true, at: early)
        #expect(service.cloudImportsInFlight[notebookImport] == late)
        // Another kind on the same store, and the share's, are their own.
        follow(.setup, finished: false, at: late)
        follow(.import, finished: false, at: late, store: "shared-store")
        #expect(service.cloudImportsInFlight.count == 3)
        // Exports and other stores don't count.
        follow(.export, finished: false, at: late)
        follow(.setup, finished: false, at: late, store: "temporary-store")
        #expect(service.cloudImportsInFlight.count == 3)
        // Its own finish takes it out; following that twice is harmless.
        follow(.import, finished: true, at: late)
        follow(.import, finished: true, at: late)
        #expect(service.cloudImportsInFlight[notebookImport] == nil)
        #expect(service.cloudImportsInFlight.count == 2)
        // As `receive` would follow one.
        let ended = Date()
        service.followCloudImportInFlight(CloudKitEventValues(
            type: .setup, isFinished: true, succeeded: true, error: nil,
            startDate: late, storeIdentifier: "private-store", endDate: ended
        ))
        #expect(service.cloudImportsInFlight.count == 1)
        #expect(service.lastCloudImportFinishedAt == ended)
    }
}
