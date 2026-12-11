// TodayWrapUpTests.swift
// Teaching or Wrap-up: the 3 PM switch and the day's hand-picked choice
// (plan "Today in two halves", step 6).

import Foundation
import Testing
@testable import CosmicDaybook

@Suite("Today wrap-up")
struct TodayWrapUpTests {

    private let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        return cal
    }()

    private func time(_ hour: Int, _ minute: Int = 0, day: Int = 10) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)) ?? .distantPast
    }

    @Test("Switches to Wrap-up at 3 PM on a school day")
    func switchesAtThree() {
        #expect(TodayWrapUp.automatic(now: time(14, 59), isSchoolDay: true, showsToday: true, calendar: calendar)
            == .teaching)
        #expect(TodayWrapUp.automatic(now: time(15), isSchoolDay: true, showsToday: true, calendar: calendar)
            == .wrapUp)
    }

    @Test("Another day, or no school, is always Teaching")
    func otherDaysTeach() {
        #expect(TodayWrapUp.mode(now: time(16), isSchoolDay: false, showsToday: true, choice: .wrapUp,
                                 calendar: calendar) == .teaching)
        #expect(TodayWrapUp.mode(now: time(16), isSchoolDay: true, showsToday: false, choice: .wrapUp,
                                 calendar: calendar) == .teaching)
        #expect(!TodayWrapUp.showsSwitch(isSchoolDay: true, showsToday: false))
        #expect(!TodayWrapUp.showsSwitch(isSchoolDay: false, showsToday: true))
        #expect(TodayWrapUp.showsSwitch(isSchoolDay: true, showsToday: true))
    }

    @Test("A hand-picked choice wins over the clock")
    func choiceWins() {
        #expect(TodayWrapUp.mode(now: time(16), isSchoolDay: true, showsToday: true, choice: .teaching,
                                 calendar: calendar) == .teaching)
        #expect(TodayWrapUp.mode(now: time(10), isSchoolDay: true, showsToday: true, choice: .wrapUp,
                                 calendar: calendar) == .wrapUp)
    }

    @Test("Looks again at 3 PM, and not after")
    func nextSwitch() {
        #expect(TodayWrapUp.nextSwitch(after: time(9), calendar: calendar) == time(15))
        #expect(TodayWrapUp.nextSwitch(after: time(15), calendar: calendar) == nil)
        #expect(TodayWrapUp.nextSwitch(after: time(17), calendar: calendar) == nil)
    }

    @Test("The choice is kept per day, and picking the clock's mode forgets it")
    func choiceStorage() throws {
        let suite = "TodayWrapUpTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let day = time(16)
        let nextDay = time(16, day: 11)
        TodayWrapUp.setChoice(.teaching, for: day, automatic: .wrapUp, in: defaults)
        #expect(TodayWrapUp.choice(for: day, in: defaults) == .teaching)
        #expect(TodayWrapUp.choice(for: nextDay, in: defaults) == nil)

        TodayWrapUp.setChoice(.wrapUp, for: day, automatic: .wrapUp, in: defaults)
        #expect(TodayWrapUp.choice(for: day, in: defaults) == nil)
    }
}
