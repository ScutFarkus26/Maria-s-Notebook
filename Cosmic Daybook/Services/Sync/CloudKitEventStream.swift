import CoreData
import Foundation
import Synchronization

/// The shared observer of `NSPersistentCloudKitContainer.eventChangedNotification`:
/// every CloudKit event, with the container that posted it, handed on to the
/// app's listeners. The classic notification, not the iOS 27 typed messages:
/// the Daybook Assistant compiles this file and targets iOS 18.
///
/// It starts listening at the first subscription, so a listener made before the
/// stores open hears their setup events. Each event reaches every handler on the
/// main queue, before the post returns and in the order posted, as an observer on
/// `.main` did; handlers run in the order they subscribed.
@MainActor
final class CloudKitEventStream {
    /// One event, and the container that posted it (the notification's `object`).
    nonisolated struct Event: Sendable {
        let container: NSPersistentCloudKitContainer?
        let event: NSPersistentCloudKitContainer.Event

        /// The event a CloudKit event notification carries; nil for any other.
        init?(notification: Notification) {
            guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event
            else { return nil }
            self.event = event
            container = notification.object as? NSPersistentCloudKitContainer
        }

        /// The configuration of the event's store in the container that posted it.
        var storeConfiguration: String? {
            container?.persistentStoreCoordinator.persistentStores
                .first { $0.identifier == event.storeIdentifier }?.configurationName
        }
    }

    /// One handler's place in the stream.
    nonisolated struct Subscription: Sendable {
        fileprivate let id: UUID
        fileprivate let stream: CloudKitEventStream

        /// Stops the handler, from any thread (an owner's `deinit`, a sequence's end).
        func cancel() {
            stream.remove(id)
        }
    }

    typealias Handler = @MainActor @Sendable (Event) -> Void

    static let shared = CloudKitEventStream()

    /// In subscription order; behind a lock so a subscription can end off the main actor.
    nonisolated private let handlers = Mutex<[(id: UUID, handler: Handler)]>([])
    private var observer: (any NSObjectProtocol)?

    private init() {}

    /// Calls `handler` with every event from now on, until the subscription is cancelled.
    func subscribe(_ handler: @escaping Handler) -> Subscription {
        startIfNeeded()
        let id = UUID()
        handlers.withLock { $0.append((id: id, handler: handler)) }
        return Subscription(id: id, stream: self)
    }

    /// Every event from now on, as a sequence. Listening starts as this returns,
    /// and stops when the sequence is dropped or its task cancelled.
    func events(
        bufferingPolicy: AsyncStream<Event>.Continuation.BufferingPolicy = .unbounded
    ) -> AsyncStream<Event> {
        let (events, continuation) = AsyncStream.makeStream(of: Event.self, bufferingPolicy: bufferingPolicy)
        let subscription = subscribe { _ = continuation.yield($0) }
        continuation.onTermination = { _ in subscription.cancel() }
        return events
    }

    nonisolated private func remove(_ id: UUID) {
        handlers.withLock { entries in entries.removeAll { $0.id == id } }
    }

    private func startIfNeeded() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let event = Event(notification: note) else { return }
            // `queue: .main` runs this on the main thread; the block's type doesn't say so.
            MainActor.assumeIsolated { self?.deliver(event) }
        }
    }

    private func deliver(_ event: Event) {
        // A copy, so a handler can cancel a subscription (its own too) as it runs.
        for entry in handlers.withLock({ $0 }) { entry.handler(event) }
    }
}
