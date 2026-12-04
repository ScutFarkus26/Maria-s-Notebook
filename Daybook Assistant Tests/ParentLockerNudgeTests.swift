import Foundation
import Testing
import UserNotifications
@testable import Daybook_Assistant

/// The "hasn't reached ParentLocker yet" nudge and the next morning's missed
/// day line (Assistant audit 2026-12-04, item 1).
@Suite("ParentLocker nudge and missed day")
@MainActor
struct ParentLockerNudgeTests {

    private let defaults: UserDefaults = {
        let name = "ParentLockerNudgeTests-\(UUID().uuidString)"
        return UserDefaults(suiteName: name) ?? .standard
    }()

    private let calendar = AppCalendar.shared

    private func day(_ month: Int, _ day: Int, hour: Int = 8) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)) ?? Date()
    }

    // MARK: - The nudge

    @Test("Owed and not yet set up schedules it; owed again keeps it; nothing owed removes it")
    func steps() {
        #expect(ParentLockerNudge.step(owes: true, scheduledThisEpisode: false) == .schedule)
        #expect(ParentLockerNudge.step(owes: true, scheduledThisEpisode: true) == .keep)
        #expect(ParentLockerNudge.step(owes: false, scheduledThisEpisode: true) == .remove)
        #expect(ParentLockerNudge.step(owes: false, scheduledThisEpisode: false) == .remove)
    }

    @Test("The nudge comes five minutes after a send is owed, once, and goes when the send lands")
    func schedulesOnceThenClears() async {
        let center = FakeReminderCenter()
        await ParentLockerNudge.bringUpToDate(owes: true, center: center, defaults: defaults)
        #expect(center.ids(ParentLockerNudge.identifier) == [ParentLockerNudge.identifier])
        let trigger = center.pending[ParentLockerNudge.identifier]?.trigger as? UNTimeIntervalNotificationTrigger
        #expect(trigger?.timeInterval == ParentLockerNudge.delay)
        #expect(ParentLockerNudge.delay == 300)

        await ParentLockerNudge.bringUpToDate(owes: true, center: center, defaults: defaults)
        #expect(center.adds == 1, "a later change doesn't push the nudge back")

        await ParentLockerNudge.bringUpToDate(owes: false, center: center, defaults: defaults)
        #expect(center.ids(ParentLockerNudge.identifier).isEmpty)

        await ParentLockerNudge.bringUpToDate(owes: true, center: center, defaults: defaults)
        #expect(center.adds == 2, "a new send owed later gets its own nudge")
    }

    @Test("Without permission for notifications nothing is set up, and nothing is asked")
    func noPermission() async {
        let center = FakeReminderCenter()
        center.status = .denied
        await ParentLockerNudge.bringUpToDate(owes: true, center: center, defaults: defaults)
        #expect(center.adds == 0)
        #expect(center.authorizationRequests == 0)
    }

    @Test("Leaving the class takes the nudge and the missed day away")
    func leaveClears() async {
        let center = FakeReminderCenter()
        await ParentLockerNudge.bringUpToDate(owes: true, center: center, defaults: defaults)
        ParentLockerNudge.recordMissedDay(day(12, 3), hadSend: false, defaults: defaults)
        await ParentLockerNudge.cancelAll(center: center, defaults: defaults)
        #expect(center.ids(ParentLockerNudge.identifier).isEmpty)
        #expect(ParentLockerNudge.missedDay(defaults: defaults) == nil)
    }

    @Test("The nudge's words")
    func words() {
        let request = ParentLockerNudge.request()
        #expect(request.content.title == "Attendance hasn't reached ParentLocker yet")
        #expect(request.content.body == "Open Daybook Assistant to send it.")
        #expect(ParentLockerNudge.isNudge(request.identifier))
    }

    // MARK: - The missed day

    @Test("A missed day is kept with whether it had gone, and cleared")
    func missedDayKept() throws {
        ParentLockerNudge.recordMissedDay(day(12, 3, hour: 14), hadSend: true, defaults: defaults)
        let missed = try #require(ParentLockerNudge.missedDay(defaults: defaults))
        #expect(missed.day == AppCalendar.startOfDay(day(12, 3)))
        #expect(missed.hadSend)
        ParentLockerNudge.clearMissedDay(defaults: defaults)
        #expect(ParentLockerNudge.missedDay(defaults: defaults) == nil)
    }

    @Test("The line shows from the next day for a week, and not once someone sent the whole day")
    func showsMissedDay() {
        let missed = (day: day(12, 3), hadSend: false)
        #expect(!ParentLockerNudge.showsMissedDay(missed, sentNow: false, today: day(12, 3)), "not the same day")
        #expect(ParentLockerNudge.showsMissedDay(missed, sentNow: false, today: day(12, 4)))
        #expect(ParentLockerNudge.showsMissedDay(missed, sentNow: false, today: day(12, 10)))
        #expect(!ParentLockerNudge.showsMissedDay(missed, sentNow: false, today: day(12, 11)), "over a week")
        #expect(!ParentLockerNudge.showsMissedDay(missed, sentNow: true, today: day(12, 4)), "the backstop sent it")
        let changes = (day: day(12, 3), hadSend: true)
        #expect(ParentLockerNudge.showsMissedDay(changes, sentNow: true, today: day(12, 4)), "changes after it went")
    }

    @Test("The line and button name the day plainly")
    func lineWords() {
        let today = day(12, 4) // a Friday
        #expect(ParentLockerNudge.missedLine(day: day(12, 3), hadSend: false, today: today)
            == "Yesterday's attendance never reached ParentLocker.")
        #expect(ParentLockerNudge.missedLine(day: day(12, 3), hadSend: true, today: today)
            == "Some of yesterday's changes never reached ParentLocker.")
        #expect(ParentLockerNudge.sendTitle(day: day(12, 3), today: today) == "Send Yesterday's")
        #expect(ParentLockerNudge.sendTitle(day: day(11, 30), today: today) == "Send Monday's")
        // Friday's dropped send, seen on Monday: the weekday keeps its capital.
        #expect(ParentLockerNudge.missedLine(day: day(11, 27), hadSend: true, today: day(11, 30))
            == "Some of Friday's changes never reached ParentLocker.")
        #expect(ParentLockerNudge.missedLine(day: day(11, 27), hadSend: false, today: day(11, 30))
            == "Friday's attendance never reached ParentLocker.")
    }
}
