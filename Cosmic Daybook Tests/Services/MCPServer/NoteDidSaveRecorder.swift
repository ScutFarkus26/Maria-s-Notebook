import Foundation
import Synchronization
@testable import CosmicDaybook

/// Collects the note ids `.noteDidSave` announces while it is alive. Other
/// tests may post at the same time, so a test looks for its own note's id
/// rather than counting.
final class NoteDidSaveRecorder: Sendable {
    private final class Received: Sendable {
        let ids = Mutex<[UUID]>([])
    }

    private let received: Received
    private let observer: Mutex<(any NSObjectProtocol)?>

    init() {
        let received = Received()
        self.received = received
        let token = NotificationCenter.default.addObserver(
            forName: .noteDidSave, object: nil, queue: nil
        ) { notification in
            guard let id = notification.object as? UUID else { return }
            received.ids.withLock { $0.append(id) }
        }
        observer = Mutex(token)
    }

    var ids: [UUID] { received.ids.withLock { $0 } }

    func stop() {
        observer.withLock { token in
            if let token { NotificationCenter.default.removeObserver(token) }
            token = nil
        }
    }
}
