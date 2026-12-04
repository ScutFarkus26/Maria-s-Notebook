import Foundation
import Testing
@testable import Daybook_Assistant

/// "School Is in Session Today" on a day the guide's calendar calls no
/// school (Assistant audit 2026-12-04, item 5): a note kept on this iPhone
/// only, offered today on a phone that may mark it.
@Suite("School is in session today")
@MainActor
struct AssistantSchoolInSessionTests {

    private let defaults: UserDefaults = {
        UserDefaults(suiteName: "AssistantSchoolInSessionTests-\(UUID().uuidString)") ?? .standard
    }()

    private func day(_ month: Int, _ day: Int) -> Date {
        AppCalendar.shared.date(from: DateComponents(year: 2026, month: month, day: day, hour: 9)) ?? Date()
    }

    @Test("Confirming today notes today only")
    func confirmsToday() {
        let today = day(12, 4)
        #expect(!AssistantSchoolInSession.isConfirmed(today, defaults: defaults))
        AssistantSchoolInSession.confirm(today, now: today, defaults: defaults)
        #expect(AssistantSchoolInSession.isConfirmed(today, defaults: defaults))
        #expect(AssistantSchoolInSession.isConfirmed(today.addingTimeInterval(4 * 3600), defaults: defaults))
        #expect(!AssistantSchoolInSession.isConfirmed(day(12, 5), defaults: defaults))
    }

    @Test("Notes older than a week are dropped, and leaving forgets them all")
    func prunesAndForgets() {
        AssistantSchoolInSession.confirm(day(11, 20), now: day(11, 20), defaults: defaults)
        AssistantSchoolInSession.confirm(day(12, 4), now: day(12, 4), defaults: defaults)
        #expect(!AssistantSchoolInSession.isConfirmed(day(11, 20), defaults: defaults))
        #expect(AssistantSchoolInSession.isConfirmed(day(12, 4), defaults: defaults))
        AssistantSchoolInSession.forgetAll(defaults: defaults)
        #expect(!AssistantSchoolInSession.isConfirmed(day(12, 4), defaults: defaults))
    }

    @Test("Offered today, on a phone that may mark, on a day not locked")
    func offers() {
        #expect(AssistantSchoolInSession.offers(isToday: true, mayWrite: true, isLocked: false))
        #expect(!AssistantSchoolInSession.offers(isToday: false, mayWrite: true, isLocked: false))
        #expect(!AssistantSchoolInSession.offers(isToday: true, mayWrite: false, isLocked: false), "View only")
        #expect(!AssistantSchoolInSession.offers(isToday: true, mayWrite: true, isLocked: true))
    }

    @Test("The question says the guide's calendar doesn't change")
    func words() {
        #expect(AssistantSchoolInSession.buttonTitle == "School Is in Session Today")
        #expect(AssistantSchoolInSession.questionMessage.contains("The guide's calendar doesn't change."))
        #expect(AssistantSchoolInSession.confirmTitle == "Take Attendance")
    }
}
