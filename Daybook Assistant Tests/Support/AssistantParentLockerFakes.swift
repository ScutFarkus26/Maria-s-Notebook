import Foundation
import CoreData
import Synchronization
import UserNotifications
import Testing
@testable import Daybook_Assistant

// What the ParentLocker tests run on: a ParentLocker phone in memory, sites in
// memory, and a notification center that counts its reads.

// MARK: - A ParentLocker device in memory

/// One signed-in phone over a one-class site whose save waits until the
/// test lets it go, on a clock that moves only by hand.
@MainActor
struct ParentLockerTestDevice {
    static let wren = UUID()

    let site: ParentLockerHeldSaveSite
    let store: ParentLockerCountingStore
    let secrets: ParentLockerCountingSecrets
    let unsent = ParentLockerMemoryUnsentStore()
    let clock: ParentLockerTestClock
    let sync: ParentLockerSync

    init(
        secrets: ParentLockerCountingSecrets = ParentLockerCountingSecrets(signedIn: true), arrivalClosed: Bool = true
    ) {
        let site = ParentLockerHeldSaveSite()
        self.site = site
        // Monday 2026-10-12, 8:00.
        clock = ParentLockerTestClock(
            AppCalendar.shared.date(from: DateComponents(year: 2026, month: 10, day: 12, hour: 8)) ?? Date()
        )
        store = ParentLockerCountingStore(state: ParentLockerDay(
            method: .parentLocker, site: "school.parentlocker.test", role: .assistant, isSchoolDay: true,
            arrivalClosed: arrivalClosed,
            children: [ParentLockerPlanner.Child(id: Self.wren, firstName: "Wren", lastName: "Halloway")],
            marks: [Self.wren: ParentLockerPlanner.DayMark(
                statusRaw: AttendanceStatus.present.rawValue, absenceReasonRaw: AbsenceReason.none.rawValue
            )]
        ))
        self.secrets = secrets
        var dependencies = ParentLockerSync.Dependencies(store: store)
        dependencies.secrets = secrets
        dependencies.makeTransport = { _, _, _ in ParentLockerHeldSaveTransport(site: site) }
        dependencies.clock = clock
        dependencies.policy = .live
        dependencies.unsent = unsent
        dependencies.refusals = ParentLockerMemoryRefusalStore()
        dependencies.importsExpected = false
        dependencies.isInForeground = { true }
        sync = ParentLockerSync(dependencies: dependencies)
        sync.start(watching: nil)
    }
}

/// One daily class holding Wren Halloway, whose save can be held.
@MainActor
final class ParentLockerHeldSaveSite {
    nonisolated static let course = ParentLockerCourse(
        courseID: 7101, name: "Upper Elementary", period: 1, attendanceReportID: "990101"
    )
    private(set) var isHoldingSave = false
    private(set) var saves = 0
    private var held: CheckedContinuation<Void, Never>?
    private var isReleased = false

    func roster() -> ParentLockerRoster {
        let student = ParentLockerRosterStudent(json: .object([
            "student_id": .int(60001),
            "first_name": .string("Wren"),
            "last_name": .string("Halloway"),
            "alternate_name": .string(""),
            "attendance": .object([
                "attendance_code": .object(["id": .string("")]),
                "attendance_code_id": .string(""),
                "comment": .string(""),
                "confirmed": .bool(false),
                "is_locked": .bool(false),
                "student_id": .int(60001),
                "course_id": .int(Self.course.courseID)
            ])
        ]))
        return ParentLockerRoster(course: Self.course, students: student.map { [$0] } ?? [], marks: [
            ParentLockerMark(id: "701", name: "Present", type: "present"),
            ParentLockerMark(id: "703", name: "Absent", type: "absent")
        ])
    }

    /// A save: waits until `releaseSave`.
    func save() async {
        saves += 1
        guard !isReleased else { return }
        isHoldingSave = true
        await withCheckedContinuation { held = $0 }
        isHoldingSave = false
    }

    func releaseSave() {
        isReleased = true
        held?.resume()
        held = nil
    }
}

nonisolated struct ParentLockerHeldSaveTransport: ParentLockerTransport {
    let site: ParentLockerHeldSaveSite

    func courses(on day: Date?) async throws -> [ParentLockerCourse] { [ParentLockerHeldSaveSite.course] }

    func roster(course: ParentLockerCourse, date: Date) async throws -> ParentLockerRoster {
        await site.roster()
    }

    func save(batch: ParentLockerPlanner.Batch) async throws -> ParentLockerSaveReply {
        await site.save()
        return ParentLockerSaveReply()
    }
}

/// A sign-in that is there or not, counting the cookie deletes.
nonisolated final class ParentLockerCountingSecrets: ParentLockerSecrets {
    private let deletes = Mutex(0)
    private let signedIn: Bool

    init(signedIn: Bool) { self.signedIn = signedIn }

    var cookieDeletes: Int { deletes.withLock { $0 } }

    func credential(site: String) throws -> ParentLockerKeychain.Credential? {
        signedIn ? ParentLockerKeychain.Credential(email: "wren@school.test", password: "made-up") : nil
    }
    func hasPassword(site: String) throws -> Bool { signedIn }
    func passwordModified(site: String) throws -> Date? { signedIn ? Date(timeIntervalSinceReferenceDate: 0) : nil }
    func savePassword(_ credential: ParentLockerKeychain.Credential, site: String) throws {}
    func deletePassword(site: String) throws {}
    func cookies(site: String) throws -> [ParentLockerCookie] {
        signedIn ? [ParentLockerCookie(name: "PHPSESSID", value: "good", domain: site)] : []
    }
    func saveCookies(_ cookies: [ParentLockerCookie], site: String) throws {}
    func deleteCookies(site: String) throws { deletes.withLock { $0 += 1 } }
}

/// One phone's notebook: the day as `state` holds it, counting its reads.
@MainActor
final class ParentLockerCountingStore: ParentLockerStore {
    var state: ParentLockerDay
    var recordedSends: [Date] = []
    /// Reads of the day and of children's marks.
    var reads = 0

    init(state: ParentLockerDay) { self.state = state }

    var site: String { state.site }

    func day(_ day: Date, withChildren: Bool) -> ParentLockerDay {
        reads += 1
        var result = state
        result.sentToParentLocker = state.sentToParentLocker || !recordedSends.isEmpty
        if !withChildren {
            result.children = []
            result.marks = [:]
        }
        return result
    }

    func children(inRecords records: [NSManagedObjectID], on day: Date) -> Set<UUID> { [] }

    func marks(of children: Set<UUID>, on day: Date) -> [UUID: ParentLockerPlanner.DayMark] {
        reads += 1
        return state.marks.filter { children.contains($0.key) }
    }

    func recordSend(on day: Date) -> Bool {
        recordedSends.append(day)
        return true
    }

    func noteNotExpected(on day: Date) {}

    func writeMatches(_ matches: [UUID: String?]) -> Bool { true }
}

/// The tests' notification center, counting the permission reads too.
@MainActor
final class CountingReminderCenter: ReminderCenter {
    let inner = FakeReminderCenter()
    private(set) var statusReads = 0

    func authorizationStatus() async -> UNAuthorizationStatus {
        statusReads += 1
        return await inner.authorizationStatus()
    }
    func requestAuthorization() async -> Bool { await inner.requestAuthorization() }
    func pendingRequests() async -> [UNNotificationRequest] { await inner.pendingRequests() }
    func removePendingRequests(withIdentifiers identifiers: [String]) {
        inner.removePendingRequests(withIdentifiers: identifiers)
    }
    func add(_ request: UNNotificationRequest) async throws { try await inner.add(request) }
}

// MARK: - A ParentLocker that holds its saves

/// A count a test's closures add to.
@MainActor
final class ParentLockerSendCount {
    var value = 0
}

/// Holds every save until `open()`: ParentLocker slow to answer.
@MainActor
final class ParentLockerSaveGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    /// A save is waiting at the gate.
    var waiting: Bool { !waiters.isEmpty }

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        let waiting = waiters
        waiters = []
        for waiter in waiting { waiter.resume() }
    }
}

/// `ParentLockerTestSite`'s requests, with each save held at `gate`.
nonisolated struct ParentLockerSlowTransport: ParentLockerTransport {
    let inner: ParentLockerTestTransport
    let gate: ParentLockerSaveGate

    func courses(on day: Date?) async throws -> [ParentLockerCourse] { try await inner.courses(on: day) }

    func roster(course: ParentLockerCourse, date: Date) async throws -> ParentLockerRoster {
        try await inner.roster(course: course, date: date)
    }

    func save(batch: ParentLockerPlanner.Batch) async throws -> ParentLockerSaveReply {
        await gate.wait()
        return try await inner.save(batch: batch)
    }
}

// MARK: - Two classes, one that can't be read

/// Two daily classes: Ari Cedar's and Maya Stone's. Maya's class list can't
/// be reached; every save is kept.
@MainActor
final class ParentLockerTwoClassSite {
    nonisolated static let ariClass = ParentLockerCourse(
        courseID: 6201, name: "Upper Elementary", period: 1, attendanceReportID: "990101"
    )
    nonisolated static let mayaClass = ParentLockerCourse(
        courseID: 6202, name: "Adolescent", period: 1, attendanceReportID: "990102"
    )

    var saves: [ParentLockerPlanner.Batch] = []

    func roster(_ course: ParentLockerCourse) throws -> ParentLockerRoster {
        guard course.courseID == Self.ariClass.courseID else { throw ParentLockerError.unreachable }
        let ari = ParentLockerRosterStudent(json: .object([
            "student_id": .int(51001),
            "first_name": .string("Ari"),
            "last_name": .string("Cedar"),
            "alternate_name": .string(""),
            "attendance": .object([
                "attendance_code": .object(["id": .string("")]),
                "attendance_code_id": .string(""),
                "comment": .string(""),
                "confirmed": .bool(false),
                "is_locked": .bool(false),
                "student_id": .int(51001),
                "course_id": .int(course.courseID)
            ])
        ]))
        return ParentLockerRoster(course: course, students: ari.map { [$0] } ?? [], marks: ParentLockerTestSite.marks)
    }
}

/// `ParentLockerTwoClassSite`'s three requests.
nonisolated struct ParentLockerTwoClassTransport: ParentLockerTransport {
    let site: ParentLockerTwoClassSite

    func courses(on day: Date?) async throws -> [ParentLockerCourse] {
        [ParentLockerTwoClassSite.ariClass, ParentLockerTwoClassSite.mayaClass]
    }

    func roster(course: ParentLockerCourse, date: Date) async throws -> ParentLockerRoster {
        try await MainActor.run { try site.roster(course) }
    }

    func save(batch: ParentLockerPlanner.Batch) async throws -> ParentLockerSaveReply {
        await MainActor.run { site.saves.append(batch) }
        return ParentLockerSaveReply()
    }
}

// MARK: - A ParentLocker site in memory

/// One daily class holding Ari Cedar and Maya Stone, the marks each holds,
/// and every save made of it.
@MainActor
final class ParentLockerTestSite {
    nonisolated static let course = ParentLockerCourse(
        courseID: 6101, name: "Upper Elementary", period: 1, attendanceReportID: "990001"
    )
    nonisolated static let marks = [
        ParentLockerMark(id: "701", name: "Present", type: "present"),
        ParentLockerMark(id: "702", name: "Late", type: "late"),
        ParentLockerMark(id: "703", name: "Absent", type: "absent")
    ]

    struct Kid {
        let first: String
        let last: String
        var markID: String?
    }

    /// By ParentLocker's student id.
    var kids: [Int: Kid] = [
        50001: Kid(first: "Ari", last: "Cedar"),
        50002: Kid(first: "Maya", last: "Stone")
    ]
    var saves: [ParentLockerPlanner.Batch] = []
    /// How many more requests fail as unreachable.
    var failuresLeft = 0
    /// Today's page lists the class as not expecting attendance.
    var notExpectedToday = false

    fileprivate func check() throws {
        guard failuresLeft > 0 else { return }
        failuresLeft -= 1
        throw ParentLockerError.unreachable
    }

    fileprivate func roster() -> ParentLockerRoster {
        let students = kids.sorted { $0.key < $1.key }.compactMap { id, kid in
            ParentLockerRosterStudent(json: .object([
                "student_id": .int(id),
                "first_name": .string(kid.first),
                "last_name": .string(kid.last),
                "alternate_name": .string(""),
                "attendance": .object([
                    "attendance_code": .object(["id": .string(kid.markID ?? "")]),
                    "attendance_code_id": .string(kid.markID ?? ""),
                    "comment": .string(""),
                    "confirmed": .bool(kid.markID != nil),
                    "is_locked": .bool(false),
                    "student_id": .int(id),
                    "course_id": .int(Self.course.courseID)
                ])
            ]))
        }
        return ParentLockerRoster(course: Self.course, students: students, marks: Self.marks)
    }

    fileprivate func apply(_ batch: ParentLockerPlanner.Batch) {
        saves.append(batch)
        for entry in batch.entries {
            guard let id = Int(entry.studentID) else { continue }
            kids[id]?.markID = entry.attendance["attendance_code"]?["id"]?.stringValue
        }
    }

    /// The class's sync on `context`, as the Assistant makes it, over this
    /// site, signed in, on a clock set to `now` that moves only by hand.
    func sync(on context: NSManagedObjectContext, at now: Date) -> (ParentLockerSync, ParentLockerTestClock) {
        let clock = ParentLockerTestClock(now)
        var dependencies = ParentLockerSync.Dependencies(store: ParentLockerCoreDataStore(
            context: context, sendRecorded: { _ in }, fixedRole: .assistant
        ))
        dependencies.secrets = ParentLockerTestSecrets()
        dependencies.makeTransport = { _, _, _ in ParentLockerTestTransport(site: self) }
        dependencies.clock = clock
        dependencies.policy = .live
        dependencies.unsent = ParentLockerMemoryUnsentStore()
        dependencies.refusals = ParentLockerMemoryRefusalStore()
        dependencies.importsExpected = false
        let sync = ParentLockerSync(dependencies: dependencies)
        sync.refreshSignIn()
        return (sync, clock)
    }
}

/// The site's three requests, against `ParentLockerTestSite`.
nonisolated struct ParentLockerTestTransport: ParentLockerTransport {
    let site: ParentLockerTestSite

    func courses(on day: Date?) async throws -> [ParentLockerCourse] {
        try await MainActor.run {
            try site.check()
            let course = ParentLockerTestSite.course
            guard day == nil, site.notExpectedToday else { return [course] }
            return [ParentLockerCourse(
                courseID: course.courseID, name: course.name, period: course.period,
                attendanceReportID: course.attendanceReportID, reportStatus: "not_expected"
            )]
        }
    }

    func roster(course: ParentLockerCourse, date: Date) async throws -> ParentLockerRoster {
        try await MainActor.run {
            try site.check()
            return site.roster()
        }
    }

    func save(batch: ParentLockerPlanner.Batch) async throws -> ParentLockerSaveReply {
        try await MainActor.run {
            try site.check()
            site.apply(batch)
            return ParentLockerSaveReply()
        }
    }
}

/// Time moves only when a test says; the sync's own wake never fires.
nonisolated final class ParentLockerTestClock: ParentLockerClock {
    private let current: Mutex<Date>

    init(_ start: Date) { current = Mutex(start) }

    var now: Date { current.withLock { $0 } }

    func advance(by seconds: TimeInterval) { current.withLock { $0 = $0.addingTimeInterval(seconds) } }

    func sleep(until deadline: Date) async throws {
        try await Task.sleep(for: .seconds(1_000_000))
    }
}

/// A sign-in that's always there: a made-up password and a working cookie.
nonisolated struct ParentLockerTestSecrets: ParentLockerSecrets {
    private static let credential = ParentLockerKeychain.Credential(email: "ari@school.test", password: "made-up")

    func credential(site: String) throws -> ParentLockerKeychain.Credential? { Self.credential }
    func hasPassword(site: String) throws -> Bool { true }
    func passwordModified(site: String) throws -> Date? { Date(timeIntervalSinceReferenceDate: 0) }
    func savePassword(_ credential: ParentLockerKeychain.Credential, site: String) throws {}
    func deletePassword(site: String) throws {}
    func cookies(site: String) throws -> [ParentLockerCookie] {
        [ParentLockerCookie(name: "PHPSESSID", value: "good", domain: site)]
    }
    func saveCookies(_ cookies: [ParentLockerCookie], site: String) throws {}
    func deleteCookies(site: String) throws {}
}
