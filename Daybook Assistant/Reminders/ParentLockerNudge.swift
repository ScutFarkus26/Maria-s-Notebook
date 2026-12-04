import Foundation
import OSLog
import UserNotifications

/// When attendance this iPhone owes ParentLocker hasn't gone (Assistant audit
/// 2026-12-04, item 1). ParentLocker's sends and retries (30 s, 2 min, 5 min)
/// run only while the app runs, and the app has no background refresh: a
/// phone locked or put away with a send still to go held it until the app
/// was opened again, and at midnight what was still owed was dropped without
/// a word.
///
/// - **The nudge.** While a send of this phone's own is owed today
///   (`ParentLockerSync.owesSendToday`: Close Arrival & Send, Send Now, a
///   failed send waiting to retry, or a change made after arrival closed),
///   one local notification waits `delay` out: "Attendance hasn't reached
///   ParentLocker yet." It goes the moment nothing is owed (the send record
///   landed), whichever way the phone learns it: a run, an import, a return
///   to the app. Once per episode: after it's been set up it isn't set up
///   again until the owed send has gone, so a push-woken refresh after it
///   rang doesn't ring it twice. Never while the app is in front: the bar
///   says so there (`ArrivalReminderDelegate`).
/// - **The missed day.** When a new day drops a send still owed
///   (`ParentLockerSync.onUnsentDayDropped`, at midnight or at the first
///   launch after), the day is kept here, so the next morning the bar says
///   "Yesterday's attendance never reached ParentLocker." with a Send for
///   that day (the existing Send Now for another day, which asks first). It
///   goes once that day reads as sent, once she's sent it, or after
///   `missedDayLimit`.
enum ParentLockerNudge {

    nonisolated static let identifier = "parentlocker-not-sent"
    /// How long after a send falls owed the nudge rings, if it's still owed:
    /// past the 30-s and 2-min retries, which a phone in front would make.
    nonisolated static let delay: TimeInterval = 5 * 60
    nonisolated static let title = "Attendance hasn't reached ParentLocker yet"
    nonisolated static let body = "Open Daybook Assistant to send it."

    private static let scheduledKey = "ParentLockerNudge.scheduled"
    private static let missedDayKey = "ParentLockerNudge.missedDay"
    private static let missedSentKey = "ParentLockerNudge.missedDayHadSend"

    nonisolated static func isNudge(_ identifier: String) -> Bool { identifier == Self.identifier }

    // MARK: - The nudge

    /// What the nudge should do now.
    enum Step: Equatable {
        /// Set it up, `delay` from now.
        case schedule
        /// Leave it: already set up (or rung) for this owed send.
        case keep
        /// Take it away (pending and shown), and forget the episode.
        case remove
    }

    /// Pure, for the tests: owed and not set up yet this episode schedules;
    /// owed and set up keeps; nothing owed removes.
    static func step(owes: Bool, scheduledThisEpisode: Bool) -> Step {
        guard owes else { return .remove }
        return scheduledThisEpisode ? .keep : .schedule
    }

    /// Brings the nudge up to date with what's owed. Not asked for
    /// permission: the alert belongs on screen.
    static func bringUpToDate(owes: Bool, center: any ReminderCenter, defaults: UserDefaults = .standard) async {
        switch step(owes: owes, scheduledThisEpisode: defaults.bool(forKey: scheduledKey)) {
        case .keep:
            return
        case .remove:
            defaults.removeObject(forKey: scheduledKey)
            let pending = await center.pendingRequests().contains { isNudge($0.identifier) }
            if pending { center.removePendingRequests(withIdentifiers: [identifier]) }
            center.removeDeliveredRequests(withIdentifiers: [identifier])
        case .schedule:
            let status = await center.authorizationStatus()
            guard status == .authorized || status == .provisional || status == .ephemeral else { return }
            do {
                try await center.add(request())
                defaults.set(true, forKey: scheduledKey)
            } catch {
                Logger.app(category: "reminders").error("ParentLocker nudge not set up")
            }
        }
    }

    static func request(after delay: TimeInterval = delay) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
        return UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
    }

    /// Leave, or the Sample Class: no nudge, and no missed day.
    static func cancelAll(center: any ReminderCenter, defaults: UserDefaults = .standard) async {
        await bringUpToDate(owes: false, center: center, defaults: defaults)
        clearMissedDay(defaults: defaults)
    }

    // MARK: - The missed day

    /// How long a missed day's line stays without anyone sending it.
    static let missedDayLimit = 7

    /// A new day dropped `day`'s owed send. `hadSend`: the day read as sent
    /// to ParentLocker then (only changes after it were owed).
    static func recordMissedDay(_ day: Date, hadSend: Bool, defaults: UserDefaults = .standard) {
        defaults.set(AppCalendar.startOfDay(day).timeIntervalSince1970, forKey: missedDayKey)
        defaults.set(hadSend, forKey: missedSentKey)
    }

    static func clearMissedDay(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: missedDayKey)
        defaults.removeObject(forKey: missedSentKey)
    }

    /// The day kept, and whether it had been sent when it was dropped.
    static func missedDay(defaults: UserDefaults = .standard) -> (day: Date, hadSend: Bool)? {
        guard let seconds = defaults.object(forKey: missedDayKey) as? Double else { return nil }
        return (Date(timeIntervalSince1970: seconds), defaults.bool(forKey: missedSentKey))
    }

    /// Whether the missed day's line shows today: a day before today, within
    /// `missedDayLimit`, and, when the whole day was owed, still not sent by
    /// anyone (the guide's backstop may have sent it overnight).
    static func showsMissedDay(
        _ missed: (day: Date, hadSend: Bool), sentNow: Bool, today: Date,
        calendar: Calendar = AppCalendar.shared
    ) -> Bool {
        let day = calendar.startOfDay(for: missed.day), start = calendar.startOfDay(for: today)
        guard day < start else { return false }
        let age = calendar.dateComponents([.day], from: day, to: start).day ?? 0
        guard age <= missedDayLimit else { return false }
        return missed.hadSend || !sentNow
    }

    /// "Yesterday's attendance never reached ParentLocker.", "Friday's…", or
    /// for changes after the day went, "Some of yesterday's changes never
    /// reached ParentLocker."
    static func missedLine(day: Date, hadSend: Bool, today: Date, calendar: Calendar = AppCalendar.shared) -> String {
        let name = dayName(day, today: today, calendar: calendar)
        return hadSend
            ? "Some of \(name.lowercasedFirst) changes never reached ParentLocker."
            : "\(name) attendance never reached ParentLocker."
    }

    /// "Yesterday's", "Friday's", or "Nov 28's" for a day more than a week back.
    static func dayName(_ day: Date, today: Date, calendar: Calendar = AppCalendar.shared) -> String {
        let start = calendar.startOfDay(for: today)
        let age = calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: start).day ?? 0
        if age == 1 { return "Yesterday's" }
        let style: Date.FormatStyle = age < 7
            ? Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.wide)
            : Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).month(.abbreviated).day()
        return day.formatted(style) + "'s"
    }

    /// The missed day's button: "Send Yesterday's", "Send Friday's".
    static func sendTitle(day: Date, today: Date, calendar: Calendar = AppCalendar.shared) -> String {
        "Send " + dayName(day, today: today, calendar: calendar)
    }
}

private extension String {
    /// "Yesterday's" → "yesterday's"; a weekday or date keeps its capital.
    var lowercasedFirst: String {
        hasPrefix("Yesterday") ? prefix(1).lowercased() + dropFirst() : self
    }
}
