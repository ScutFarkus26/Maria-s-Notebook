import Foundation
import Network
import Observation
import OSLog

/// Tries the waiting marks again when the network comes back or changes,
/// and keeps what the phone says about its network and power for the sync
/// line and the share step.
///
/// Her marks go into the classroom share only while the app runs, and a pass
/// that couldn't reach iCloud rests before its next try. Nothing noticed the
/// network returning: Wi-Fi dropped on the way out to the car line, the marks
/// failed, and when the phone rejoined Wi-Fi or moved to cellular they waited
/// out the rest, or until she tapped again or reopened the app. Now a path
/// that becomes usable, or moves between Wi-Fi and cellular, tries what waits
/// once the link has settled.
///
/// A trigger, never a gate: a mark is tried after every save whatever the
/// path says, since a path can claim to be online when it isn't, and the
/// other way round. A wrong answer here costs at most one extra try.
///
/// The network coming back, or moving to another usable one (Wi-Fi to
/// cellular, or onto a phone's hotspot), also runs the ParentLocker sync's
/// return path, as coming back to the app does (bug hunt 2026-10-20, #16): a
/// send that gave up while the phone was offline waited for the next trip
/// away and back. A dead school Wi-Fi straight to cellular never went
/// through no network at all, so it never retried (bug hunt 2026-11-05,
/// #18). Not while the sync's wait for the first import runs, so a link
/// flapping between kinds doesn't keep restarting it, or just after the app
/// came back, whose own return has run it (`runsParentLockerReturn`).
///
/// Two settings on the phone hold iCloud's work back, and the watch follows
/// both (`Hold`): Low Data Mode on the network she's on, and Low Power Mode.
/// When either goes off, the waiting marks are tried at once.
///
/// One per stack (`AssistantStack`), stopped when a rebuild closes it. The
/// sync line reads `current` and `hold` to say whether marks wait for a
/// network, for a setting to go off, or iCloud is just hard to reach; the
/// share step reads `clearToSend` to tell a stall from being offline or
/// held (`AssistantShareAttacher.sendLooksStalled`).
@MainActor
@Observable
final class AssistantNetworkWatch {
    private static let logger = Logger.app(category: "networkWatch")

    /// The kind of link a path runs over.
    nonisolated enum Interface: Sendable, Equatable {
        case wifi, cellular, wired, other
    }

    /// What the watch needs of a network path.
    nonisolated struct PathState: Sendable, Equatable {
        var usable: Bool
        var interface: Interface
        /// The network is in Low Data Mode (`NWPath.isConstrained`): a
        /// setting on the phone, kept per Wi-Fi network and for cellular,
        /// that holds back iCloud's updates along with other background
        /// traffic (`Hold.lowDataMode`).
        var lowDataMode: Bool
        /// A network the phone counts as costly (`NWPath.isExpensive`):
        /// cellular, or Wi-Fi from a phone's hotspot. Its change on the same
        /// kind of link is a move to another network.
        var expensive: Bool

        init(usable: Bool, interface: Interface, lowDataMode: Bool = false, expensive: Bool = false) {
            self.usable = usable
            self.interface = interface
            self.lowDataMode = lowDataMode
            self.expensive = expensive
        }

        init(_ path: NWPath) {
            usable = path.status == .satisfied
            lowDataMode = path.isConstrained
            expensive = path.isExpensive
            interface = if path.usesInterfaceType(.wifi) {
                .wifi
            } else if path.usesInterfaceType(.cellular) {
                .cellular
            } else if path.usesInterfaceType(.wiredEthernet) {
                .wired
            } else {
                .other
            }
        }
    }

    /// A setting on this iPhone that holds iCloud's work back, as the phone
    /// reports it. Core Data's upload of her marks asks the system before
    /// each try, and the system says no while Low Power Mode is on, until
    /// the battery is back up or the phone is plugged in (Apple's TN3163);
    /// a network in Low Data Mode holds iCloud's updates the same way.
    /// Neither can be overridden by the app, and a relaunch or a rebuilt
    /// stack doesn't lift them: only the setting going off does. The sync
    /// line names the one that's on and where to turn it off
    /// (`AssistantSyncStatusView`); the share step doesn't count failures
    /// under one as a stall (`clearToSend`). On 2026-10-22 and 2026-10-23
    /// Nicole's marks sat all morning on the school Wi-Fi and went once she
    /// turned Wi-Fi off, which is what a Low Data Mode set on that Wi-Fi
    /// would do; the line used to say only that iCloud was hard to reach.
    nonisolated enum Hold: Sendable, Equatable {
        /// The network the phone is on is in Low Data Mode.
        case lowDataMode(Interface)
        case lowPowerMode
    }

    /// How long a new link settles before the retry: a phone joining Wi-Fi
    /// reports a path before traffic flows on it.
    static let settle: Duration = .seconds(3)

    /// Whether moving from `old` to `new` should try the waiting marks: the
    /// network came back, moved to another network, or left Low Data
    /// Mode (she turned it off for this network, or moved to one without
    /// it). The first path (`old` nil) only sets the scene: the launch
    /// already tries them.
    nonisolated static func shouldRetry(from old: PathState?, to new: PathState) -> Bool {
        guard let old, new.usable else { return false }
        return cameBack(from: old, to: new) || (old.lowDataMode && !new.lowDataMode)
    }

    /// Whether moving from `old` to `new` gives ParentLocker a network to try
    /// again on: from no usable path to one, or from one usable network to
    /// another (Apple's sign of a move between two satisfied paths: the kind
    /// of link, or `isExpensive`, changes). The first path only sets the scene.
    nonisolated static func cameBack(from old: PathState?, to new: PathState) -> Bool {
        guard let old, new.usable else { return false }
        return !old.usable || old.interface != new.interface || old.expensive != new.expensive
    }

    /// The hold that's on for a phone on `path` with Low Power Mode
    /// `lowPowerMode`, if any. Low Data Mode first: it goes with the network
    /// she's on, which is what a stuck morning has looked like. No hold is
    /// named without a usable path: being offline comes first.
    nonisolated static func hold(on path: PathState?, lowPowerMode: Bool) -> Hold? {
        guard let path, path.usable else { return nil }
        if path.lowDataMode { return .lowDataMode(path.interface) }
        return lowPowerMode ? .lowPowerMode : nil
    }

    /// How soon after the app became active the network's return counts as
    /// part of that return: a phone rejoins Wi-Fi as it wakes, and `settle`
    /// adds its few seconds.
    nonisolated static let returnOverlap: TimeInterval = 10

    /// Whether the network's return runs ParentLocker's return path. Not
    /// while the sync still waits for its first import (a return to the app
    /// started that wait, and the import comes with the network), and not
    /// within `returnOverlap` of the app becoming active, whose own return
    /// ran it seconds before: the two together restarted the wait (review of
    /// the 2026-10-20 fixes). `activeSince` is nil while the app isn't
    /// active. Pure, for the tests.
    nonisolated static func runsParentLockerReturn(awaitingImport: Bool, activeSince: Date?, now: Date) -> Bool {
        guard !awaitingImport else { return false }
        guard let activeSince else { return true }
        return now.timeIntervalSince(activeSince) >= returnOverlap
    }

    /// The network the phone is on, as last reported: nil before the first
    /// path. The sync line (`AssistantSyncStatusView`) tells "back online"
    /// from "trouble reaching iCloud" by it, and the share step a stall
    /// from being offline.
    private(set) var current: PathState?

    /// Low Power Mode is on (`ProcessInfo.isLowPowerModeEnabled`), followed
    /// as it changes.
    private(set) var lowPowerMode = false

    /// The hold that's on, if any (`hold(on:lowPowerMode:)`).
    var hold: Hold? { Self.hold(on: current, lowPowerMode: lowPowerMode) }

    /// Whether marks can be expected to reach iCloud: a usable network with
    /// no hold on; nil before the first path. Failing on such a path is what
    /// the share step calls a stall (`AssistantShareAttacher.sendLooksStalled`).
    var clearToSend: Bool? {
        guard let current else { return nil }
        return current.usable && hold == nil
    }

    @ObservationIgnored private var reader: Task<Void, Never>?
    @ObservationIgnored private var powerReader: Task<Void, Never>?
    @ObservationIgnored private var pendingRetry: Task<Void, Never>?
    /// A change waiting to settle came back from no network, or moved to
    /// another kind of link.
    @ObservationIgnored private var pendingCameBack = false
    /// The path as it stood when the last change settled (the first path
    /// before any): an `isExpensive` flip on the same kind of link is a move
    /// only if it's still flipped from this once the link settles.
    @ObservationIgnored private var settled: PathState?
    @ObservationIgnored private let settle: Duration
    @ObservationIgnored private let retry: @MainActor () -> Void
    @ObservationIgnored private let cameBack: @MainActor () -> Void

    /// Follows `paths`, calling `retry` once a change has settled for
    /// `settle`, and `cameBack` too when the network came back or moved to
    /// another; and `powerModes` (Low Power Mode as it stands, then each
    /// change), calling `retry` at once when it goes off. Tests pass their
    /// own paths, power modes and settle; the default `powerModes` never
    /// says anything.
    init(
        paths: AsyncStream<PathState>,
        powerModes: AsyncStream<Bool> = AsyncStream { $0.finish() },
        settle: Duration = AssistantNetworkWatch.settle,
        retry: @escaping @MainActor () -> Void,
        cameBack: @escaping @MainActor () -> Void = {}
    ) {
        self.settle = settle
        self.retry = retry
        self.cameBack = cameBack
        reader = Task { [weak self] in
            var last: PathState?
            for await path in paths {
                guard let self else { return }
                follow(path, after: last)
                last = path
            }
        }
        powerReader = Task { [weak self] in
            for await on in powerModes {
                guard let self else { return }
                followPower(on)
            }
        }
    }

    /// The system's paths, from a fresh `NWPathMonitor`, and its Low Power
    /// Mode. The network coming back reaches the class's ParentLocker sync,
    /// when one is running and hasn't just run its return
    /// (`runsParentLockerReturn`).
    static func live(retry: @escaping @MainActor () -> Void) -> AssistantNetworkWatch {
        AssistantNetworkWatch(paths: systemPaths(), powerModes: systemPowerModes(), retry: retry) {
            guard let sync = ParentLockerSync.current, runsParentLockerReturn(
                awaitingImport: sync.awaitingImport, activeSince: ArrivalReminderTaps.activeSince, now: Date()
            ) else { return }
            sync.appReturned()
        }
    }

    /// Ends the watch: no retry starts after this.
    func stop() {
        reader?.cancel()
        reader = nil
        powerReader?.cancel()
        powerReader = nil
        pendingRetry?.cancel()
        pendingRetry = nil
    }

    deinit {
        reader?.cancel()
        powerReader?.cancel()
        pendingRetry?.cancel()
    }

    private func follow(_ path: PathState, after last: PathState?) {
        current = path
        if last == nil { settled = path }
        if !path.usable {
            // Gone again before the link settled: nothing to try on. The
            // next usable path is a return of its own.
            pendingRetry?.cancel()
            pendingRetry = nil
            pendingCameBack = false
            return
        }
        guard Self.shouldRetry(from: last, to: path) else { return }
        // Changes within the settle time make one retry, after the last;
        // a return among them reaches ParentLocker once too.
        if Self.changedLink(from: last, to: path) { pendingCameBack = true }
        pendingRetry?.cancel()
        pendingRetry = Task { [weak self, settle] in
            do { try await Task.sleep(for: settle) } catch { return }
            guard let self, !Task.isCancelled else { return }
            Self.logger.notice("The network came back or changed: waiting marks are tried")
            pendingRetry = nil
            let returned = Self.returns(changedLink: pendingCameBack, from: settled, to: current)
            pendingCameBack = false
            settled = current
            retry()
            if returned { cameBack() }
        }
    }

    /// From no usable path to one, or onto another kind of link: a return
    /// at once, however the link goes on (`cameBack` without `isExpensive`).
    nonisolated static func changedLink(from old: PathState?, to new: PathState) -> Bool {
        guard let old, new.usable else { return false }
        return !old.usable || old.interface != new.interface
    }

    /// Whether a change that has settled reaches ParentLocker: the link came
    /// back or changed kind meanwhile, or the path now is another network
    /// than the one that last settled (`cameBack`, `isExpensive` included). An
    /// `isExpensive` flip back and forth on the same Wi-Fi that ends where it
    /// was is no move: on weak school Wi-Fi each flap ran the sync's return
    /// and restarted its 20-s wait for the import (review of the 2026-11-05
    /// fixes, W10). One that holds for `settle` is: a phone's hotspot.
    nonisolated static func returns(changedLink: Bool, from settled: PathState?, to now: PathState?) -> Bool {
        guard let now else { return false }
        return changedLink || cameBack(from: settled, to: now)
    }

    /// Low Power Mode going off tries the waiting marks at once: Core Data's
    /// upload is let through again from then, and the share call waits on
    /// it. There's no link to settle.
    private func followPower(_ on: Bool) {
        let wasOn = lowPowerMode
        lowPowerMode = on
        guard wasOn, !on else { return }
        Self.logger.notice("Low Power Mode went off: waiting marks are tried")
        retry()
    }

    /// `NWPathMonitor`'s paths as `PathState`s. Its iterator isn't
    /// `Sendable`, so one task reads it; ending the stream cancels the
    /// monitor.
    private static func systemPaths() -> AsyncStream<PathState> {
        AsyncStream { continuation in
            let monitor = NWPathMonitor()
            // Detached, so the paths are read off the main actor for as long as the stream lasts.
            let task = Task.detached {
                for await path in monitor { continuation.yield(PathState(path)) }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
                monitor.cancel()
            }
        }
    }

    /// Low Power Mode as it stands, then each change
    /// (`NSProcessInfoPowerStateDidChange`, posted off the main thread).
    private static func systemPowerModes() -> AsyncStream<Bool> {
        AsyncStream { continuation in
            let center = NotificationCenter.default
            // The token is only handed back to the center that made it.
            nonisolated(unsafe) let observer = center.addObserver(
                forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: nil
            ) { _ in continuation.yield(ProcessInfo.processInfo.isLowPowerModeEnabled) }
            continuation.yield(ProcessInfo.processInfo.isLowPowerModeEnabled)
            continuation.onTermination = { _ in center.removeObserver(observer) }
        }
    }
}
