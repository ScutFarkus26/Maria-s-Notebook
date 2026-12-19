import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Settings › Schedules' Block time panel (2026-12-19): the sentence under
/// it for each Repeats choice, what still has to be picked, and what Add
/// Block writes.
@Suite("Settings › Schedules: Block time")
@MainActor
struct BlockTimeDraftTests {

    /// An English calendar in New York, so dates read the same everywhere.
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .gmt
        return calendar
    }()

    /// Tuesday, December 22, 2026.
    private static let tuesday: Date = {
        let noon = calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 12)) ?? Date()
        return calendar.startOfDay(for: noon)
    }()

    /// Assembly from 1:30 to 2:15, for the whole class.
    private func assembly() -> BlockTimeDraft {
        var draft = BlockTimeDraft(day: Self.tuesday, calendar: Self.calendar)
        draft.title = "Assembly"
        draft.from = 13 * 60 + 30
        draft.to = 14 * 60 + 15
        return draft
    }

    private func summary(_ draft: BlockTimeDraft, children: [String] = []) -> String {
        draft.summary(
            day: Self.tuesday, childNames: children, calendar: Self.calendar, locale: Locale(identifier: "en_US")
        )
    }

    // MARK: - The sentence, by Repeats

    @Test("Does not repeat: that date only")
    func doesNotRepeat() {
        #expect(summary(assembly()) == "Up next plans no lessons from 1:30 to 2:15 on Tuesday, Dec 22 only.")
    }

    @Test("Every school day: from that date on")
    func everySchoolDay() {
        var draft = assembly()
        draft.repeats = .everySchoolDay
        #expect(summary(draft) == "Up next plans no lessons from 1:30 to 2:15 every school day from Dec 22 on.")
    }

    @Test("Every week on…: the days picked, in week order, from that date on")
    func everyWeek() {
        var draft = assembly()
        draft.repeats = .everyWeek
        #expect(draft.weekdays == [.tuesday])
        #expect(summary(draft) == "Up next plans no lessons from 1:30 to 2:15 on Tuesdays, every week from Dec 22 on.")
        draft.weekdays = [.thursday, .monday, .tuesday]
        #expect(summary(draft) == "Up next plans no lessons from 1:30 to 2:15 on Mondays, Tuesdays and Thursdays, "
            + "every week from Dec 22 on.")
    }

    @Test("Every other week isn't offered: a block can only repeat every week")
    func noEveryOtherWeek() {
        #expect(BlockTimeDraft.Repeats.allCases.map(\.label) == [
            "Does not repeat", "Every school day", "Every week on…"
        ])
    }

    @Test("The whole day, and some children, change the sentence's words")
    func wholeDayAndChildren() {
        var draft = assembly()
        draft.wholeDay = true
        #expect(summary(draft) == "Up next plans no lessons all day on Tuesday, Dec 22 only.")
        draft.wholeDay = false
        draft.who = .someChildren
        draft.childIDs = [UUID(), UUID()]
        #expect(summary(draft, children: ["Maya S", "Ezra K"])
            == "Up next plans no lessons for Maya S and Ezra K from 1:30 to 2:15 on Tuesday, Dec 22 only.")
        #expect(BlockTimeDraft.childList(["Maya S", "Ezra K", "Lucy B", "Ari T", "Bea N"])
            == "Maya S, Ezra K and 3 others")
    }

    @Test("What still has to be picked shows instead, and stops Add Block")
    func problems() {
        var draft = assembly()
        #expect(draft.canAdd)
        draft.who = .someChildren
        #expect(summary(draft) == "Choose the children it's for.")
        #expect(!draft.canAdd)
        draft.who = .wholeClass
        draft.repeats = .everyWeek
        draft.weekdays = []
        #expect(summary(draft) == "Pick the days it repeats on.")
        draft.repeats = .never
        draft.to = draft.from
        #expect(summary(draft) == "Pick an end time after the start.")
        draft = assembly()
        draft.title = "  "
        #expect(summary(draft) == "Say what it is.")
        #expect(!draft.canAdd)
    }

    // MARK: - What Add Block writes

    @Test("Does not repeat writes one date; the others write weekly blocks from that date")
    func writes() {
        var draft = assembly()
        #expect(draft.write(on: Self.tuesday, calendar: Self.calendar) == .oneDay(Self.tuesday))
        draft.repeats = .everySchoolDay
        #expect(draft.write(on: Self.tuesday, calendar: Self.calendar)
            == .weekly([.monday, .tuesday, .wednesday, .thursday, .friday], from: Self.tuesday))
        draft.repeats = .everyWeek
        draft.weekdays = [.thursday, .tuesday]
        #expect(draft.write(on: Self.tuesday, calendar: Self.calendar)
            == .weekly([.tuesday, .thursday], from: Self.tuesday))
    }

    @Test("The whole day runs from lessons start to clean-up; children only for Some children, in roster order")
    func values() {
        let times = UpNextLedger.DayTimes(start: 8 * 60 + 45, cleanUp: 15 * 60 + 15)
        let first = UUID()
        let second = UUID()
        var draft = assembly()
        draft.childIDs = [second, first]
        let classValues = draft.values(times: times, studentOrder: [first, second])
        #expect(classValues.startMinute == 13 * 60 + 30)
        #expect(classValues.lengthMinutes == 45)
        #expect(classValues.title == "Assembly")
        #expect(classValues.studentIDs.isEmpty)

        draft.wholeDay = true
        draft.who = .someChildren
        let groupValues = draft.values(times: times, studentOrder: [first, second])
        #expect(groupValues.startMinute == 8 * 60 + 45)
        #expect(groupValues.lengthMinutes == 390)
        #expect(groupValues.studentIDs == [first.uuidString, second.uuidString])
    }

    @Test("Some children go in a person's lane, where Up next reads them as away")
    func someChildrenAreAway() throws {
        typealias Support = TimetableTestSupport
        let context = try Support.context()
        let (model, lanes) = try SchedulesPageTestSupport.setUpPage(context)
        let devora = try #require(lanes.first { $0.name == "Morah Devora" })
        var draft = BlockTimeDraft(day: Support.tuesday)
        draft.title = "Trip"
        draft.who = .someChildren
        let child = UUID()
        draft.childIDs = [child]
        let values = draft.values(times: .standard, studentOrder: [child])
        #expect(model.addOneOff(values, laneID: devora.id, on: Support.tuesday))

        let away = AwayTimes.day(from: Support.resolveStored(Support.tuesday, in: context))
        #expect(away.blocks.map(\.title) == ["Trip"])
        #expect(away.blocks.first?.studentIDs == [child.uuidString.uppercased()])
    }
}
