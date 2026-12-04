import Foundation
import CoreData
import OSLog
import UserNotifications
import Testing
@testable import Daybook_Assistant

/// A class of one with the guide's email set up, for the reminder suites.
@MainActor
enum ReminderTestClass {
    static func withEmail() throws -> CoreDataStack {
        let stack = try AssistantTestSupport.makeStack()
        let context = stack.viewContext
        AssistantTestSupport.student("Maya", "Stone", in: context)
        joined(in: context)
        setEmail(on: true, in: context)
        return stack
    }

    /// This iPhone's membership row: the upkeep rebuilds a real class's
    /// reminders only while she's in it (bug hunt 2026-10-20, #20).
    @discardableResult
    static func joined(in context: NSManagedObjectContext) -> CDClassroomMembership {
        let row = CDClassroomMembership(context: context)
        row.role = .assistant
        return row
    }

    static func setEmail(on: Bool, in context: NSManagedObjectContext) {
        let settings = AttendanceEmailLog.Settings(
            isEnabled: on, toAddresses: "office@school.org", nameOrder: .firstLast, groupByLevel: false
        )
        AttendanceEmailLog.saveSettings(settings, role: .leadGuide, in: context)
        #expect(context.safeSave())
    }
}

// A rebuild of the arrival and front-desk reminders does only the work that
// changes something: it adds only what's new or changed (2026-10-10, before
// which every rebuild added all of them again) and leaves the same requests
// pending as adding every one did.
@Suite("Reminder rebuilds do only what changes something")
@MainActor
struct ReminderRebuildTests {

    private let logger = Logger.app(category: "test")

    /// An arrival-style request on 2026-10-`day` at `hour`:`minute`.
    private func request(
        _ id: String, title: String = "Time to close arrival", day: Int, hour: Int = 8, minute: Int = 15
    ) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = "Close arrival to mark anyone not here yet absent."
        content.sound = .default
        let time = DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute)
        let trigger = UNCalendarNotificationTrigger(dateMatching: time, repeats: false)
        return UNNotificationRequest(identifier: id, content: content, trigger: trigger)
    }

    /// The rebuild before 2026-10-10: remove what's no longer wanted, then
    /// add every wanted request again.
    private func replaceAddingAll(_ requests: [UNNotificationRequest], center: FakeReminderCenter) async {
        let wanted = Set(requests.map(\.identifier))
        let stale = await center.pendingRequests().map(\.identifier)
            .filter { $0.hasPrefix("arrival-") && !wanted.contains($0) }
        center.removePendingRequests(withIdentifiers: stale)
        for request in requests { try? await center.add(request) }
    }

    /// Each pending request's words and time, by identifier.
    private func snapshot(_ center: FakeReminderCenter) -> [String: String] {
        center.pending.mapValues { request in
            let time = (request.trigger as? UNCalendarNotificationTrigger)?.dateComponents
            let when = [time?.year, time?.month, time?.day, time?.hour, time?.minute].map { "\($0 ?? -1)" }
            return request.content.title + "|" + request.content.body + "|" + when.joined(separator: "-")
        }
    }

    // MARK: - Compare first

    @Test("Comparing first leaves the same pending reminders as adding every one again")
    func compareFirstMatchesAddingAll() async {
        let pending = [
            request("arrival-12", day: 12),
            request("arrival-13", day: 13),
            request("arrival-14", day: 14),
            request("arrival-15", title: "Old words", day: 15),
            request("frontdesk-12-due", title: "Front desk email is late", day: 12, hour: 9, minute: 0)
        ]
        // 13 unchanged, 14 moved, 15 reworded, 16 new; 12 no longer wanted,
        // and the front-desk one isn't this kind's to touch.
        let wanted = [
            request("arrival-13", day: 13),
            request("arrival-14", day: 14, minute: 30),
            request("arrival-15", day: 15),
            request("arrival-16", day: 16)
        ]
        let before = FakeReminderCenter()
        before.seed(pending)
        await replaceAddingAll(wanted, center: before)
        let after = FakeReminderCenter()
        after.seed(pending)

        await ReminderRuns.replace(where: { $0.hasPrefix("arrival-") }, with: wanted, center: after, logger: logger)

        #expect(snapshot(after) == snapshot(before))
        #expect(before.adds == 4)
        #expect(after.adds == 3)
    }

    @Test("A rebuild with nothing changed adds nothing")
    func nothingChangedAddsNothing() async {
        let wanted = [request("arrival-13", day: 13), request("arrival-14", day: 14)]
        let center = FakeReminderCenter()
        center.seed(wanted)
        let before = snapshot(center)

        await ReminderRuns.replace(where: { $0.hasPrefix("arrival-") }, with: wanted, center: center, logger: logger)

        #expect(center.adds == 0)
        #expect(snapshot(center) == before)
    }

    @Test("Rebuilding the arrival and front-desk reminders with nothing changed adds none of them again")
    func secondRebuildAddsNothing() async throws {
        let stack = try ReminderTestClass.withEmail()
        let context = stack.viewContext
        let center = FakeReminderCenter()
        await ArrivalReminder.reschedule(in: context, center: center)
        await FrontDeskEmailReminder.reschedule(in: context, center: center)
        let first = center.adds
        let scheduled = snapshot(center)
        #expect(first > 0)
        #expect(first == center.ids("arrival-").count + center.ids("frontdesk-").count)

        await ArrivalReminder.reschedule(in: context, center: center)
        await FrontDeskEmailReminder.reschedule(in: context, center: center)

        #expect(center.adds == first)
        #expect(snapshot(center) == scheduled)
    }

    @Test("Once the guide's email is off, the next rebuild takes every front-desk reminder off")
    func staleRequestsStillGo() async throws {
        let stack = try ReminderTestClass.withEmail()
        let context = stack.viewContext
        let center = FakeReminderCenter()
        await FrontDeskEmailReminder.reschedule(in: context, center: center)
        #expect(!center.ids("frontdesk-").isEmpty)

        ReminderTestClass.setEmail(on: false, in: context)
        await FrontDeskEmailReminder.reschedule(in: context, center: center)

        #expect(center.ids("frontdesk-").isEmpty)
    }

    // MARK: - One rebuild per change

    @Test("The screen asks, then hands the rebuild to the upkeep's settle instead of rebuilding itself")
    func followerGoesThroughTheSettle() async throws {
        let stack = try ReminderTestClass.withEmail()
        let context = stack.viewContext
        let center = FakeReminderCenter()
        var settles = 0

        await ArrivalReminderFollower.follow(
            hasClass: true, in: context, setupDone: true, isSample: false, center: center
        ) { settles += 1 }
        #expect(settles == 1)
        #expect(center.adds == 0)
        #expect(center.pendingReads == 0)

        // No class on screen: nothing, as before.
        await ArrivalReminderFollower.follow(
            hasClass: false, in: context, setupDone: true, isSample: false, center: center
        ) { settles += 1 }
        #expect(settles == 1)
    }

    @Test("Rebuilds of one class queued behind each other run once, and every caller waits for it")
    func queuedRebuildsRunOnce() async throws {
        let stack = try ReminderTestClass.withEmail()
        let context = stack.viewContext
        let reference = FakeReminderCenter()
        await ArrivalReminder.reschedule(in: context, center: reference)
        let wanted = reference.ids("arrival-")
        #expect(!wanted.isEmpty)
        let center = FakeReminderCenter()

        let callers = (0..<5).map { _ in
            Task {
                await ArrivalReminder.reschedule(in: context, center: center)
                return center.ids("arrival-")
            }
        }
        for caller in callers {
            #expect(await caller.value == wanted)
        }
        // One read of what's pending: only the newest rebuild did the work.
        #expect(center.pendingReads == 1)
    }

    @Test("A rebuild already going finishes, and the newer one queued behind it takes off what it put back")
    func olderRebuildNeverWins() async throws {
        let stack = try ReminderTestClass.withEmail()
        let context = stack.viewContext
        let center = HeldReminderCenter()

        let older = Task { await FrontDeskEmailReminder.reschedule(in: context, center: center) }
        #expect(await eventually { center.isHolding })
        // The guide turns the email off while the older rebuild is mid-way.
        ReminderTestClass.setEmail(on: false, in: context)
        let newer = Task { await FrontDeskEmailReminder.reschedule(in: context, center: center) }
        center.open()
        await older.value
        await newer.value

        #expect(center.inner.adds > 0)
        #expect(center.inner.ids("frontdesk-").isEmpty)
    }

    @Test("Rebuilds of different classes never take each other's place")
    func otherContextsAreNotSkipped() async throws {
        let one = try ReminderTestClass.withEmail()
        let two = try ReminderTestClass.withEmail()
        let centerOne = FakeReminderCenter()
        let centerTwo = FakeReminderCenter()

        let first = Task { await ArrivalReminder.reschedule(in: one.viewContext, center: centerOne) }
        let second = Task { await ArrivalReminder.reschedule(in: two.viewContext, center: centerTwo) }
        await first.value
        await second.value

        #expect(!centerOne.ids("arrival-").isEmpty)
        #expect(centerOne.ids("arrival-") == centerTwo.ids("arrival-"))
    }
}

/// A center whose first read of the pending requests waits for `open()`, so
/// a test can hold a rebuild mid-way, its requests already built.
@MainActor
final class HeldReminderCenter: ReminderCenter {
    let inner = FakeReminderCenter()
    private(set) var isHolding = false
    private var isOpen = false
    private var held: CheckedContinuation<Void, Never>?

    func open() {
        isOpen = true
        held?.resume()
        held = nil
    }

    func authorizationStatus() async -> UNAuthorizationStatus { await inner.authorizationStatus() }

    func requestAuthorization() async -> Bool { await inner.requestAuthorization() }

    func pendingRequests() async -> [UNNotificationRequest] {
        if !isOpen {
            isHolding = true
            await withCheckedContinuation { held = $0 }
        }
        return await inner.pendingRequests()
    }

    func removePendingRequests(withIdentifiers identifiers: [String]) {
        inner.removePendingRequests(withIdentifiers: identifiers)
    }

    func add(_ request: UNNotificationRequest) async throws {
        try await inner.add(request)
    }
}

// The reminders after the 2026-10-20 bug hunt (plan "Daybook Assistant bug
// hunt 2026-10-20 fixes", agent FD): leaving the class or the sample leaves
// no reminders behind (#20, #25), a pickup set in the sample can ring (#23),
// and the reminders read the guide's days off from the classroom share only.
@Suite("Assistant reminders: leaving the class, the sample and days off")
@MainActor
struct ReminderLeaveAndSampleTests {

    /// "8:42 AM" on `day`.
    private static func time(_ hour: Int, _ minute: Int, on day: Date) -> Date {
        day.addingTimeInterval(Double(hour * 3_600 + minute * 60))
    }

    // MARK: - #20: leaving the class

    @Test("Without her membership, the upkeep's rebuild puts no reminder back (#20)")
    func noMembershipNoReminders() async throws {
        let stack = try AssistantTestSupport.makeStack()
        let context = stack.viewContext
        AssistantTestSupport.student("Maya", "Stone", in: context)
        ReminderTestClass.setEmail(on: true, in: context)
        let center = FakeReminderCenter()

        await EarlyPickupReminderUpkeep.refresh(in: context, isSample: false, center: center)

        #expect(center.ids("arrival-").isEmpty)
        #expect(center.ids("frontdesk-").isEmpty)
    }

    @Test("A rebuild already going when she leaves puts nothing back once she's gone (#20)", .timeLimit(.minutes(1)))
    func rebuildDuringLeave() async throws {
        let stack = try ReminderTestClass.withEmail()
        let context = stack.viewContext
        try pickupTomorrow(in: context)
        let membership = try #require(context.safeFetchFirst(CDClassroomMembership.ownRowsRequest()))
        let center = FirstReadHeldCenter()

        let rebuild = Task { await EarlyPickupReminderUpkeep.refresh(in: context, isSample: false, center: center) }
        #expect(await eventually { center.isHolding }, "the pickups' rebuild is mid-way")

        // Leave: the membership row goes, then every reminder comes off.
        context.delete(membership)
        #expect(context.safeSave())
        let leave = Task {
            await ArrivalReminder.cancelAll(center: center)
            await FrontDeskEmailReminder.cancelAll(center: center)
            await EarlyPickupReminder.cancelAll(center: center)
        }
        // Leave's removals wait their turn behind the rebuild, which holds
        // every kind's (bug hunt 2026-11-03 #16), so they're queued, not read.
        try await Task.sleep(for: .milliseconds(200))
        #expect(center.reads == 1)
        center.open()
        await rebuild.value
        await leave.value

        #expect(center.inner.ids("arrival-").isEmpty)
        #expect(center.inner.ids("frontdesk-").isEmpty)
        #expect(center.inner.ids("pickup-").isEmpty)
    }

    // MARK: - #23, #25: the sample's pickup reminders

    @Test("A pickup set in the Sample Class asks for notifications, so it can ring (#23)")
    func samplePickupAsks() async throws {
        let stack = try AssistantTestSupport.makeStack()
        let context = stack.viewContext
        try pickupTomorrow(in: context)
        let center = FakeReminderCenter()
        center.status = .notDetermined

        await ArrivalReminderFollower.askPermission(in: context, setupDone: false, isSample: true, center: center)

        #expect(center.authorizationRequests == 1)
    }

    @Test("Leaving the sample while its pickups are being brought up to date leaves none behind (#25)",
          .timeLimit(.minutes(1)))
    func leavingTheSampleMidRebuild() async throws {
        let stack = try AssistantTestSupport.makeStack()
        let context = stack.viewContext
        try pickupTomorrow(in: context)
        let center = FirstReadHeldCenter()

        let run = Task {
            await EarlyPickupReminder.reschedule(in: context, asksPermission: false, isSample: true, center: center)
        }
        #expect(await eventually { center.isHolding })
        let leave = Task { await EarlyPickupReminder.cancelSample(center: center) }
        try await Task.sleep(for: .milliseconds(200))
        center.open()
        await run.value
        await leave.value

        #expect(center.inner.ids("pickup-sample-").isEmpty)
    }

    // MARK: - Days off from the classroom share only

    @Test("The reminders skip the guide's days off, not her own notebook's")
    func daysOffFromTheShareOnly() async throws {
        let context = try AssistantTestSupport.splitContext()
        let shared = try AssistantTestSupport.store(CoreDataStack.sharedConfiguration, in: context)
        let privateStore = try AssistantTestSupport.store(CoreDataStack.privateConfiguration, in: context)
        let monday = try AssistantTestSupport.day("2031-01-06")
        let tuesday = try AssistantTestSupport.day("2031-01-07")
        let wednesday = try AssistantTestSupport.day("2031-01-08")

        let settings = CDAttendanceEmailSettings(context: context)
        context.assign(settings, to: shared)
        settings.isEnabled = true
        settings.toAddresses = "office@school.org"
        settings.deadlineMinutes = 540
        // Her own notebook, on the same Apple Account, has Tuesday off.
        let own = CDNonSchoolDay(context: context)
        context.assign(own, to: privateStore)
        own.date = tuesday
        // The guide has Wednesday off.
        let guides = CDNonSchoolDay(context: context)
        context.assign(guides, to: shared)
        guides.date = wednesday
        #expect(context.safeSave())

        let center = FakeReminderCenter()
        let now = Self.time(7, 0, on: monday)
        await ArrivalReminder.reschedule(in: context, now: now, center: center)
        await FrontDeskEmailReminder.reschedule(in: context, now: now, center: center)

        #expect(center.ids("arrival-").contains("arrival-" + AppCalendar.dayID(tuesday)))
        #expect(!center.ids("arrival-").contains("arrival-" + AppCalendar.dayID(wednesday)))
        #expect(center.ids("frontdesk-").contains("frontdesk-" + AppCalendar.dayID(tuesday) + "-due"))
        #expect(!center.ids("frontdesk-").contains("frontdesk-" + AppCalendar.dayID(wednesday) + "-due"))
    }

    // MARK: - Helpers

    /// Maya, leaving at 1:30 tomorrow.
    private func pickupTomorrow(in context: NSManagedObjectContext) throws {
        let today = Calendar.current.startOfDay(for: Date())
        let tomorrow = try #require(Calendar.current.date(byAdding: .day, value: 1, to: today))
        let maya = AssistantTestSupport.student("Maya", "Stone", in: context)
        let store = CDAttendanceStore(context: context, role: .assistant)
        let record = try #require(try store.ensureRecord(for: maya, on: tomorrow))
        store.updateLeavesAt(record, to: tomorrow.addingTimeInterval(13.5 * 3_600))
        #expect(context.safeSave())
        #expect(!EarlyPickupReminder.pendingPickups(in: context).isEmpty)
    }

}

/// A center whose first read of the pending requests waits for `open()`,
/// so a test can hold one rebuild mid-way; every later read goes through
/// at once, and is counted.
@MainActor
private final class FirstReadHeldCenter: ReminderCenter {
    let inner = FakeReminderCenter()
    private(set) var isHolding = false
    private(set) var reads = 0
    private var hasHeld = false
    private var isOpen = false
    private var held: CheckedContinuation<Void, Never>?

    func open() {
        isOpen = true
        held?.resume()
        held = nil
    }

    func authorizationStatus() async -> UNAuthorizationStatus { await inner.authorizationStatus() }
    func requestAuthorization() async -> Bool { await inner.requestAuthorization() }

    func pendingRequests() async -> [UNNotificationRequest] {
        reads += 1
        if !hasHeld, !isOpen {
            hasHeld = true
            isHolding = true
            await withCheckedContinuation { held = $0 }
        }
        return await inner.pendingRequests()
    }

    func removePendingRequests(withIdentifiers identifiers: [String]) {
        inner.removePendingRequests(withIdentifiers: identifiers)
    }

    func add(_ request: UNNotificationRequest) async throws { try await inner.add(request) }
}
