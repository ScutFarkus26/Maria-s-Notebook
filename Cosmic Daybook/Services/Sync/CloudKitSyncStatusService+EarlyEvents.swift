import CoreData
import Foundation
import OSLog

// MARK: - Events from the moment the stores open
//
// `configure` runs only after the window's bootstrap, and never on a launch
// with no window (a Siri intent, the MCP server). The setup events
// `loadPersistentStores` posts came before it, so a setup failure at launch (a
// schema refusal, no account) went unseen and Settings said "iCloud sync is
// on". The event stream now starts when the stores open
// (`AppBootstrapping.startStoreObservers`) and holds what arrives until
// `configure` hands it to the handlers.

/// A CloudKit event's values, read off the message when it arrives.
struct CloudKitEventValues {
    let type: NSPersistentCloudKitContainer.EventType
    let isFinished: Bool
    let succeeded: Bool
    let error: (any Error)?
    let startDate: Date
    let storeIdentifier: String?
    /// When it finished. An event buffered until `configure` is dated by
    /// this, not by when it was handled: "Last synced: now" for an import
    /// that ended before the window appeared, and a failure "since" the
    /// configure time, were both wrong (bug hunt 2026-11-02, #27).
    var endDate: Date?
}

extension CloudKitEventValues {
    init(_ event: NSPersistentCloudKitContainer.Event) {
        self.init(
            type: event.type, isFinished: event.endDate != nil, succeeded: event.succeeded,
            error: event.error, startDate: event.startDate, storeIdentifier: event.storeIdentifier,
            endDate: event.endDate
        )
    }

    /// The event a CloudKit event notification carries; nil for any other.
    init?(notification: Notification) {
        let key = NSPersistentCloudKitContainer.eventNotificationUserInfoKey
        guard let event = notification.userInfo?[key] as? NSPersistentCloudKitContainer.Event else { return nil }
        self.init(event)
    }
}

extension CloudKitSyncStatusService {

    /// Finished events kept for `configure`. A launch that never configures
    /// (Siri, the MCP server) mustn't grow the list for hours; the newest are kept.
    static let earlyEventLimit = 100

    /// Starts the CloudKit event stream for `stack` as soon as its stores are
    /// open, before `configure`. Events wait until `configure` runs with the
    /// same stack, then go to the handlers in the order they came.
    func beginEarlyEventCapture(for stack: CoreDataStack) {
        if !handlesCloudKitEvents {
            earlyCaptureStack = stack
            refollowStopsSetWithoutAStack()
        }
        startCloudKitEventStream()
    }

    /// A stop `receive` set before any stack was known named no store
    /// (`.other`), and nothing later clears one of those, so filing stayed
    /// stopped all session (2026-10-10 review, #4). Once the stack is known,
    /// those go and the buffered events are followed again, naming their
    /// stores. (An attach's stops stay.)
    private func refollowStopsSetWithoutAStack() {
        guard !stopSources.withoutStack.isEmpty else { return }
        for store in stopSources.withoutStack.subtracting(stopSources.byAttach) {
            stoppedSince[store] = nil
            stopSources.beforeConfigure.remove(store)
        }
        stopSources.withoutStack = []
        for event in bufferedEvents { followStoppedFlagBeforeConfigure(event) }
    }

    /// `configure`'s call: handles from now on, after the events buffered for
    /// this stack. Another stack's buffered events say nothing about this one,
    /// nor do the stops they set as they arrived (unless an attach found the
    /// same store dead).
    func startHandlingCloudKitEvents(for stack: CoreDataStack) {
        let sameStack = earlyCaptureStack === stack
        let buffered = sameStack ? bufferedEvents : []
        if !sameStack {
            for store in stopSources.beforeConfigure.subtracting(stopSources.byAttach) {
                stoppedSince[store] = nil
            }
        }
        stopSources.beforeConfigure = []
        stopSources.withoutStack = []
        bufferedEvents = []
        earlyCaptureStack = nil
        handlesCloudKitEvents = true
        if !buffered.isEmpty {
            Self.logger.debug("Handling \(buffered.count) CloudKit event(s) from before sync status started")
        }
        for event in buffered { handleCloudKitEvent(event) }
        startCloudKitEventStream()
    }

    /// Starts the one event listener, if it isn't running yet: a plain
    /// observer, listening as this returns, so the setup events the stores
    /// post as they open (`AppBootstrapping.startStoreObservers` starts this
    /// just before) aren't missed. A `messages(of:for:)` sequence listens
    /// only once it is first iterated: made here and iterated in a task, it
    /// missed whatever came before the task first ran (2026-11-03 review).
    /// Each event is handled on the main queue, in the order posted, and
    /// none is dropped (a dropped "finished" event would leave the syncing
    /// indicator on).
    ///
    /// - Parameters:
    ///   - center: where the events are posted (a test's own center).
    ///   - read: a notification's event, or nil for one that isn't.
    func startCloudKitEventStream(
        on center: NotificationCenter = .default,
        reading read: @escaping @MainActor (Notification) -> CloudKitEventValues?
            = CloudKitEventValues.init(notification:)
    ) {
        guard cloudKitEventObserver == nil else { return }
        // Its own observer, not `CloudKitEventStream`: tests post on their own center, with no real event.
        cloudKitEventObserver = center.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
        ) { [weak self] note in
            // On the main queue: the notification is read where it's handled.
            nonisolated(unsafe) let note = note
            MainActor.assumeIsolated {
                guard let self, let event = read(note) else { return }
                self.receive(event)
            }
        }
        cloudKitEventCenter = center
    }

    /// Stops the event listener `startCloudKitEventStream` started.
    func stopCloudKitEventStream() {
        if let observer = cloudKitEventObserver { cloudKitEventCenter?.removeObserver(observer) }
        cloudKitEventObserver = nil
        cloudKitEventCenter = nil
    }

    /// One event from the stream: handled, or kept until `configure`. Only
    /// finished events are kept; a started one only turns the spinner on.
    /// Whether the iCloud account holds filing into the classroom share is
    /// followed here, as each event arrives, before `configure` too (a launch
    /// with no window never configures, and Siri's marks are filed all the
    /// same), and only here, so a buffered event isn't counted twice. So is
    /// the stopped flag before `configure` (`followStoppedFlagBeforeConfigure`).
    func receive(_ event: CloudKitEventValues) {
        followAccountReadiness(event)
        followCloudImportInFlight(event)
        guard handlesCloudKitEvents else {
            guard event.isFinished else { return }
            followStoppedFlagBeforeConfigure(event)
            bufferedEvents.append(event)
            if bufferedEvents.count > Self.earlyEventLimit { bufferedEvents.removeFirst() }
            return
        }
        handleCloudKitEvent(event)
    }

    /// Before `configure`, the stopped flag follows each finished event as it
    /// arrives, by its store, by `handleCloudKitEvent`'s rules: a failure that
    /// marks the delegate dead stops the store as of the event's start, and
    /// a later-started import or export clears it. Until 2026-10-10 only the
    /// handlers set the flag, and a launch with no window (a Siri intent)
    /// never configures, so after a failed setup Siri's marks still went to
    /// `share(_:to:)` on a store whose setup had failed (bug hunt 2026-10-10,
    /// #1). `configure` hands the same events to the handlers; the marks are
    /// dated, so following them again there changes nothing.
    private func followStoppedFlagBeforeConfigure(_ event: CloudKitEventValues) {
        let store = syncedStore(forIdentifier: event.storeIdentifier)
        if event.succeeded {
            guard event.type == .import || event.type == .export else { return }
            clearMirroringStopped(by: store, eventStartedAt: event.startDate)
        } else if let error = event.error, Self.marksMirroringDead(type: event.type, error: error) {
            markMirroringStopped(by: store, at: event.startDate)
            stopSources.beforeConfigure.insert(store)
            if syncedStoreResolver == nil, coreDataStack == nil, earlyCaptureStack == nil {
                stopSources.withoutStack.insert(store)
            }
        }
    }

    func handleCloudKitEvent(_ event: CloudKitEventValues) {
        handleCloudKitEvent(
            type: event.type, isFinished: event.isFinished, succeeded: event.succeeded,
            error: event.error, startDate: event.startDate, storeIdentifier: event.storeIdentifier,
            endDate: event.endDate
        )
    }
}
