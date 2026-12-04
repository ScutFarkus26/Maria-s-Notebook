import Foundation
import SwiftUI
import UIKit
import CoreData
import UserNotifications
import OSLog

/// "Time to close arrival": a notification on school mornings at the time she sets
/// (8:15 unless changed), reminding her to close arrival so anyone not here
/// is marked absent. It never marks anyone itself.
///
/// Local notifications can't check the roll when they fire, so this keeps
/// one request per school day for the next `daysAhead` days and rebuilds them
/// whenever something could change the answer: launch, coming and going
/// from the app, every import from iCloud, screen or no screen
/// (`EarlyPickupReminderUpkeep`), the setting, and today's roll filling
/// up (once nobody is unmarked, today's request is withdrawn). Weekends and
/// the guide's days off come from the same `SchoolDayChecker` rule as the
/// grid's arrows.
@MainActor
enum ArrivalReminder {

    static let enabledKey = "Assistant.arrivalReminder.enabled"
    /// Minutes after midnight.
    static let timeKey = "Assistant.arrivalReminder.minutes"
    static let defaultMinutes = 8 * 60 + 15
    static let daysAhead = 10
    /// The notification's words, which setup's reminder page shows too.
    static let notificationTitle = "Time to close arrival"
    static let notificationBody = "Close arrival to mark anyone not here yet absent."
    nonisolated private static let idPrefix = "arrival-"

    /// The day's reminder's identifier.
    nonisolated static func identifier(on day: Date) -> String {
        idPrefix + AppCalendar.dayID(day)
    }

    /// Whether a delivered notification is one of these.
    nonisolated static func isReminder(_ identifier: String) -> Bool {
        identifier.hasPrefix(idPrefix)
    }

    private static let logger = Logger.app(category: "reminder")

    static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey) as? Bool ?? true
    }

    static func minutes(_ defaults: UserDefaults = .standard) -> Int {
        defaults.object(forKey: timeKey) as? Int ?? defaultMinutes
    }

    /// When the next reminders fire: the set time on each of the next `count`
    /// school days, leaving out a time already past and, when `todayIsDone`,
    /// today. The front-desk reminder's rule (`FrontDeskEmailReminder`).
    static func fireDates(
        from now: Date,
        minutes: Int,
        nonSchoolDays: Set<Date>,
        count: Int = daysAhead,
        todayIsDone: Bool,
        calendar: Calendar = AppCalendar.shared
    ) -> [Date] {
        FrontDeskEmailReminder.fireDates(
            from: now, minutes: minutes, nonSchoolDays: nonSchoolDays,
            count: count, todayIsDone: todayIsDone, calendar: calendar
        )
    }

    /// Asks for permission once, the first time a class is on screen with the
    /// reminder on.
    static func requestPermissionIfNeeded(center: any ReminderCenter = SystemReminderCenter()) async {
        guard isEnabled() else { return }
        guard await center.authorizationStatus() == .notDetermined else { return }
        _ = await center.requestAuthorization()
    }

    /// Removes every pending arrival reminder: before rescheduling, and when
    /// she leaves the classroom (they would otherwise go on firing for up to
    /// `daysAhead` school days, and a tap on one opened onboarding).
    static func cancelAll(center: any ReminderCenter = SystemReminderCenter()) async {
        await runs.run {
            await ReminderRuns.replace(where: isOurs, with: [], center: center, logger: logger)
        }
    }

    /// One rebuild at a time, each to the end (`ReminderRuns`): a rebuild
    /// the attendance screen's task started used to stop at a tab switch
    /// after removing the old reminders, leaving none.
    static let runs = ReminderRuns()

    private static func isOurs(_ id: String) -> Bool { isReminder(id) }

    /// Replaces this app's pending reminders with the ones that should be
    /// there now.
    static func reschedule(
        in context: NSManagedObjectContext,
        now: Date = Date(),
        center: any ReminderCenter = SystemReminderCenter()
    ) async {
        await runs.run(for: context) {
            await bringUpToDate(in: context, now: now, center: center)
        }
    }

    /// `reschedule`'s work, in a turn already taken: the upkeep takes all
    /// three kinds' turns at once (`EarlyPickupReminderUpkeep.refresh`).
    /// `daysOff`: the guide's days off in a range, read once for several kinds.
    static func bringUpToDate(
        in context: NSManagedObjectContext,
        now: Date,
        center: any ReminderCenter,
        nonSchoolDays daysOff: ((Range<Date>) -> Set<Date>)? = nil
    ) async {
        let requests = await wantedRequests(in: context, now: now, center: center, nonSchoolDays: daysOff)
        await ReminderRuns.replace(where: isOurs, with: requests, center: center, logger: logger)
    }

    /// The requests that should be pending now: none while the reminder is
    /// off or notifications aren't allowed.
    private static func wantedRequests(
        in context: NSManagedObjectContext,
        now: Date,
        center: any ReminderCenter,
        nonSchoolDays daysOff: ((Range<Date>) -> Set<Date>)?
    ) async -> [UNNotificationRequest] {
        guard isEnabled() else { return [] }
        let status = await center.authorizationStatus()
        guard status == .authorized || status == .provisional else { return [] }

        let calendar = AppCalendar.shared
        let start = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: daysAhead * 3, to: start) else { return [] }
        // The guide's days off, never a notebook of her own on the same
        // Apple Account (bug hunt 2026-10-20).
        let nonSchoolDays = daysOff?(start..<end)
            ?? AttendanceEmailLog.nonSchoolDays(in: start..<end, using: context, calendar: calendar)
        let dates = fireDates(
            from: now,
            minutes: minutes(),
            nonSchoolDays: nonSchoolDays,
            todayIsDone: isRollComplete(on: start, in: context),
            calendar: calendar
        )
        return dates.map { date in
            let content = UNMutableNotificationContent()
            content.title = notificationTitle
            content.body = notificationBody
            content.sound = .default
            var components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            components.calendar = calendar // The app's calendar, not the phone's (bug hunt 2026-11-03 #20).
            components.timeZone = calendar.timeZone // And the class's clock, not the phone's (review A4).
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            return UNNotificationRequest(identifier: identifier(on: date), content: content, trigger: trigger)
        }
    }

    /// Whether everyone on `day`'s roll has a mark Close Arrival would leave alone.
    static func isRollComplete(on day: Date, in context: NSManagedObjectContext) -> Bool {
        let records = (try? CDAttendanceStore(context: context, role: .assistant).loadRecords(for: day)) ?? []
        let winners = records.deduplicatedPerStudentDay()
        let roll = AssistantDayRoll.students(
            on: day, recordStudentIDs: Set(winners.map(\.studentID)), in: context
        ).compactMap { $0.id?.uuidString }
        guard !roll.isEmpty else { return false }
        // The one rule for "unmarked" (bug hunt 2026-11-06, #11): a status
        // a newer build added counts as marked here too, as on the grid.
        let byStudent = Dictionary(winners.map { ($0.studentID, $0) }, uniquingKeysWith: { first, _ in first })
        return roll.allSatisfy { !AttendanceDeduplication.closeArrivalMarks(byStudent[$0]) }
    }
}

/// Shows a reminder that fires while the app is open, and turns a tap on one
/// into "show today" for the attendance screen (and, for the front-desk
/// reminder, "open the email"). An arrival or front-desk reminder from
/// another day only opens the app (bug hunt 2026-10-20, #18).
final class ArrivalReminderTaps: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ArrivalReminderTaps()

    /// When the app last became active; nil while it isn't. A front-desk
    /// tap that brought it forward waits for iCloud before opening anything
    /// (#14), and the network coming back just after doesn't run
    /// ParentLocker's return a second time (`AssistantNetworkWatch`).
    @MainActor private(set) static var activeSince: Date?

    /// Made at launch (the app sets it as the notification delegate), so it
    /// also keeps, from then on, when the app came forward and which stores
    /// iCloud has imported into since (`AssistantFrontDeskMail.catchUp`): the
    /// import a tap's wait is for can finish before the screen listens.
    override private init() {
        super.init()
        AssistantFrontDeskMail.catchUp.cameForward(at: Date())
        let center = NotificationCenter.default
        _ = center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ArrivalReminderTaps.activeSince = Date() }
        }
        _ = center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ArrivalReminderTaps.activeSince = nil }
        }
        _ = center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AssistantFrontDeskMail.catchUp.cameForward(at: Date()) }
        }
        _ = center.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
        ) { note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event,
                  event.type == .import, event.endDate != nil, event.succeeded else { return }
            let store = event.storeIdentifier, started = event.startDate
            MainActor.assumeIsolated {
                AssistantFrontDeskMail.catchUp.importFinished(into: store, startedAt: started)
            }
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        // "Attendance hasn't reached ParentLocker yet" says nothing the bar
        // in front of her doesn't (`ParentLockerNudge`).
        ParentLockerNudge.isNudge(notification.request.identifier) ? [] : [.banner, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let identifier = response.notification.request.identifier
        await MainActor.run { Self.handleTap(identifier, now: Date()) }
    }

    /// A tapped reminder: today on screen, and for the front desk's, the
    /// email (`AssistantFrontDeskMail`). One left from an earlier day only
    /// opened the app: it used to show today and open today's email, which
    /// could go to the front desk a second time.
    @MainActor
    static func handleTap(_ identifier: String, now: Date) {
        guard isForToday(identifier, now: now) else { return }
        NotificationCenter.default.post(name: .assistantShowToday, object: nil)
        guard FrontDeskEmailReminder.isReminder(identifier) else { return }
        AssistantFrontDeskMail.tapBroughtAppForward = broughtForward(activeSince: activeSince, now: now)
        FrontDeskEmailReminder.handleTap()
    }

    /// Whether a tapped reminder is about today: an arrival or front-desk
    /// reminder carries its day; a pickup's tap only shows today, so it
    /// always counts. Pure, for the tests.
    nonisolated static func isForToday(_ identifier: String, now: Date) -> Bool {
        if FrontDeskEmailReminder.isReminder(identifier) {
            return FrontDeskEmailReminder.isReminder(identifier, on: now)
        }
        if ArrivalReminder.isReminder(identifier) {
            return identifier == ArrivalReminder.identifier(on: now)
        }
        return true
    }

    /// How soon after the app became active a tap still counts as the one
    /// that brought it forward: the tap can be handled just before or just
    /// after the app says it's active.
    nonisolated static let forwardWindow: TimeInterval = 2

    /// Whether a tap brought the app forward: it wasn't active, or became
    /// active only just now. Pure, for the tests.
    nonisolated static func broughtForward(activeSince: Date?, now: Date) -> Bool {
        guard let activeSince else { return true }
        return now.timeIntervalSince(activeSince) < forwardWindow
    }
}

/// Keeps the arrival reminders in step with the roll: rebuilt on every full
/// load (a day change, a return to the app, an import that may bring the
/// guide's calendar) and whenever today's unmarked count moves, so today's
/// goes once everyone's marked. The front-desk email reminder follows the
/// same loads, and a send recorded here, so today's goes once the email has.
/// The early-pickup reminders follow the loads too, and her own pickup edits
/// and marks (a child marked Left Early or absent loses theirs).
///
/// The screen only asks for notifications. The rebuild itself goes through
/// the upkeep's one-second settle (`EarlyPickupReminderUpkeep`), which every
/// import and trip to the background feeds too, so a change both see
/// rebuilds once: each used to rebuild here and again there, and 22 marks
/// set off about 22 rebuilds in a row.
///
/// A modifier of its own, like `AssistantReloadOnReturn`: read in the
/// attendance screen's body, `loadGeneration` would redraw the whole grid on
/// every reload, which `Row`'s Equatable exists to avoid.
struct ArrivalReminderFollower: ViewModifier {
    let viewModel: AssistantAttendanceViewModel?
    let context: NSManagedObjectContext
    @Environment(AssistantBootstrapper.self) private var bootstrapper

    private var signature: String {
        guard let viewModel else { return "" }
        let today = viewModel.isToday ? viewModel.unmarkedCount : -1
        return "\(viewModel.loadGeneration)|\(today)|\(viewModel.frontDesk.sendsRecorded)|\(pickupSignature)"
    }

    /// Changes only when a pickup or the mark of a child with one does.
    private var pickupSignature: String {
        guard let viewModel else { return "" }
        let marks = viewModel.rows.filter { $0.leavesAt != nil }.map { "\($0.id)\($0.status.rawValue)" }
        return "\(viewModel.pickupEdits)|" + marks.joined(separator: ",")
    }

    func body(content: Content) -> some View {
        content.task(id: signature) {
            await Self.follow(hasClass: viewModel?.rows.isEmpty == false, in: context) {
                bootstrapper.pickupRemindersMayHaveChanged()
            }
        }
    }

    /// Asks for notifications the first time a class is on screen, then
    /// hands the rebuild of all three reminders to the upkeep (`rebuild`).
    static func follow(
        hasClass: Bool,
        in context: NSManagedObjectContext,
        setupDone: Bool = AssistantOnboarding.setupDone(),
        isSample: Bool = AssistantSampleClass.isActive,
        center: any ReminderCenter = SystemReminderCenter(),
        rebuild: @MainActor () -> Void
    ) async {
        guard hasClass else { return }
        await askPermission(in: context, setupDone: setupDone, isSample: isSample, center: center)
        rebuild()
    }

    /// The question each reminder's rebuild used to ask here, before the
    /// upkeep (which never asks: the alert belongs on screen) did the
    /// rebuilding. The sample class rings its pickups, so Leaving Early… can
    /// be tried there, and asks for nothing else. Setup's reminder page asks,
    /// in its own words: until setup is done an alert would land on top of it
    /// instead, the pickups' included. Setup never shows over the sample,
    /// which is open before she has joined (and so before setup), so there
    /// the pickups ask anyway: they never asked, and never rang (bug hunt
    /// 2026-10-20, #23).
    ///
    /// Not Now in setup asks for nothing at all, the pickups' included, until
    /// she turns a reminder on (`AssistantSetupReminder.declinedInSetup`).
    static func askPermission(
        in context: NSManagedObjectContext,
        setupDone: Bool,
        isSample: Bool,
        center: any ReminderCenter,
        defaults: UserDefaults = .standard
    ) async {
        guard setupDone || isSample, !AssistantSetupReminder.declinedInSetup(defaults) else { return }
        guard await center.authorizationStatus() == .notDetermined else { return }
        if !isSample { await ArrivalReminder.requestPermissionIfNeeded(center: center) }
        if EarlyPickupReminder.isEnabled(), !EarlyPickupReminder.pendingPickups(in: context).isEmpty {
            await EarlyPickupReminder.requestPermissionIfNeeded(center: center)
        }
        guard !isSample else { return }
        if FrontDeskEmailReminder.isEnabled(), AttendanceEmailLog.settings(in: context)?.canSendAttendance == true {
            _ = await FrontDeskEmailReminder.requestPermission(center: center)
        }
    }
}

extension ArrivalReminder {
    /// Minutes after midnight, as the time a picker shows.
    static func timeOfDay(_ minutes: Binding<Int>, calendar: Calendar = .current) -> Binding<Date> {
        Binding(
            get: { FrontDeskEmailReminder.clockTime(minutes.wrappedValue, on: Date(), calendar: calendar) ?? Date() },
            set: { date in
                let parts = calendar.dateComponents([.hour, .minute], from: date)
                minutes.wrappedValue = (parts.hour ?? 8) * 60 + (parts.minute ?? 15)
            }
        )
    }
}
