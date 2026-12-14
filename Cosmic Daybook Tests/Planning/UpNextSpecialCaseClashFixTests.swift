import CoreData
import Foundation
import Synchronization
import Testing
@testable import CosmicDaybook

/// Clashes settled child by child and newest first, two only ins, turning
/// one back on, the move up that never beats the strand wait limit, the
/// teacher's own sentence, and records-only writes announcing themselves.
@Suite("Up next: special cases, clashes and the rest")
@MainActor
struct UpNextSpecialCaseClashFixTests {

    private let calendar = AppCalendar.shared

    private func weekday(_ date: Date) -> Int { calendar.component(.weekday, from: date) }

    /// Two days in a row, told apart by their weekdays.
    private static let dayOne = Date(timeIntervalSince1970: 1_797_000_000)
    private static let dayTwo = dayOne.addingTimeInterval(86_400)
    private static let days = [dayOne, dayTwo].map {
        UpNextTimingDay(day: $0, start: 8 * 60 + 45, cleanUp: 15 * 60 + 15)
    }

    @Test("Two only ins for the same child and subject: the newer wins, the older bars nothing")
    func twoOnlyIns() throws {
        var fixture = UpNextFixture(children: ["Ava"])
        fixture.strand("Math", "Fractions", count: 9)
        fixture.current("Ava", .math, "Fractions")
        fixture.give("Ava", "Fractions-1", on: -10)
        let tomorrow = try #require(fixture.input.upcomingSchoolDays.first)
        let older = UpNextException(
            kind: .onlyIn, children: ["Ava"], subject: .math, weekdays: [weekday(fixture.input.today)],
            addedAt: UpNextFixture.day(-3)
        )
        let newer = UpNextException(
            kind: .onlyIn, children: ["Ava"], subject: .math, weekdays: [weekday(tomorrow)],
            addedAt: UpNextFixture.day(-1)
        )
        #expect(older.clashes(with: newer))
        var input = fixture.input
        UpNextException.apply([older, newer], to: &input, calendar: calendar)
        let result = UpNextEngine.plan(input)
        #expect(!result.today.picks.contains { $0.subject == .math })
        let math = try #require(result.preview.first?.picks.first { $0.subject == .math })
        #expect(math.specialCaseID == newer.id)

        // The running list follows the same one: only the newer's day is kept.
        let dayOneOnly = UpNextException(
            kind: .onlyIn, children: ["Ava"], subject: .math, weekdays: [weekday(Self.dayOne)],
            addedAt: UpNextFixture.day(-3)
        )
        let dayTwoOnly = UpNextException(
            kind: .onlyIn, children: ["Ava"], subject: .math, weekdays: [weekday(Self.dayTwo)],
            addedAt: UpNextFixture.day(-1)
        )
        let pick = UpNextPick(lessonID: "Fractions-2", subject: .math, children: ["Ava"])
        let limits = UpNextTimingDays.limits(
            for: pick, days: Self.days, exceptions: [dayOneOnly, dayTwoOnly], names: ["AVA": "Ava"],
            calendar: calendar
        )
        #expect(limits[Self.dayOne]?.half == nil && limits[Self.dayOne] != nil)
        #expect(limits[Self.dayTwo] == nil)
    }

    @Test("An only in for several children loses only for the child a newer case names")
    func perChild() {
        let several = UpNextException(
            kind: .onlyIn, children: ["Ava", "Bea"], part: .morning, subject: .math,
            weekdays: [weekday(Self.dayOne)], addedAt: UpNextFixture.day(-3)
        )
        let bea = UpNextException(
            kind: .onlyIn, children: ["Bea"], subject: .math, weekdays: [weekday(Self.dayTwo)],
            addedAt: UpNextFixture.day(-1)
        )
        let inForce = UpNextException.inForce([several, bea], on: Self.dayOne, calendar: calendar)
        #expect(inForce.map(\.id) == [several.id, bea.id])
        #expect(inForce.first?.children == ["Ava"])
        #expect(UpNextException.overruled([several, bea]) == [several.id: bea.id])

        let names = ["AVA": "Ava", "BEA": "Bea"]
        let forBea = UpNextTimingDays.limits(
            for: UpNextPick(lessonID: "Fractions-2", subject: .math, children: ["Bea"]), days: Self.days,
            exceptions: [several, bea], names: names, calendar: calendar
        )
        #expect(forBea[Self.dayOne]?.half == nil && forBea[Self.dayOne]?.words.hasPrefix("Bea") == true)
        #expect(forBea[Self.dayTwo] == nil)
        let forAva = UpNextTimingDays.limits(
            for: UpNextPick(lessonID: "Fractions-2", subject: .math, children: ["Ava"]), days: Self.days,
            exceptions: [several, bea], names: names, calendar: calendar
        )
        #expect(forAva[Self.dayOne]?.half == .morning)
        #expect(forAva[Self.dayTwo] != nil && forAva[Self.dayTwo]?.half == nil)
    }

    @Test("Settled newest first: one a newer case overrules overrules nothing itself")
    func chains() {
        let first = UpNextException(kind: .moveUp, children: ["Ava"], addedAt: UpNextFixture.day(-3))
        let second = UpNextException(kind: .moveDown, children: ["Ava"], addedAt: UpNextFixture.day(-2))
        let third = UpNextException(kind: .moveUp, children: ["Ava"], addedAt: UpNextFixture.day(-1))
        let all = [first, second, third]
        #expect(UpNextException.overruled(all) == [second.id: third.id])
        #expect(Set(UpNextException.inForce(all, on: UpNextFixture.day(0), calendar: calendar).map(\.id))
            == [first.id, third.id])
    }

    @Test("Turned back on: kept today and added now, so it wins a clash; a passed not on asks when")
    func turnedBackOn() throws {
        let today = UpNextFixture.day(0)
        let now = today.addingTimeInterval(9 * 3600)
        var up = UpNextException(kind: .moveUp, children: ["Ava"], addedAt: UpNextFixture.day(-9))
        up.endedOn = UpNextLedger.dayString(UpNextFixture.day(-2), calendar: calendar)
        up.endSeenOn = UpNextLedger.dayString(UpNextFixture.day(-1), calendar: calendar)
        let down = UpNextException(kind: .moveDown, children: ["Ava"], addedAt: UpNextFixture.day(-5))
        #expect(UpNextException.overruled([up, down]) == [up.id: down.id])
        let back = try #require(up.turnedBackOn(today: today, now: now, calendar: calendar))
        #expect(back.keptOn == UpNextLedger.dayString(today, calendar: calendar))
        #expect(back.addedAt == now && back.endSeenOn == nil && back.endedOn == nil)
        #expect(UpNextException.overruled([back, down]) == [down.id: back.id])

        let passedDay = UpNextLedger.dayString(UpNextFixture.day(-3), calendar: calendar)
        let notOnce = UpNextException(kind: .notOn, children: ["Ava"], span: .oneDay, day: passedDay)
        #expect(notOnce.turnedBackOn(today: today, calendar: calendar) == nil)
        let notOnMath = UpNextException(
            kind: .notOn, children: ["Ava"], span: .oneDay, day: passedDay, part: .morning, subject: .math
        )
        #expect(notOnMath.turnedBackOn(today: today, calendar: calendar) == nil)
        let notOnWeekly = UpNextException(
            kind: .notOn, children: ["Ava"], span: .untilDate, until: passedDay, weekdays: [weekday(today)]
        )
        #expect(notOnWeekly.turnedBackOn(today: today, calendar: calendar)?.span == .everyWeek)
    }

    @Test("A strand past the wait limit goes first, even over a move up's subject")
    func strandLimitBeforeMoves() {
        func fixture(languageGiven: Int) -> UpNextFixture {
            var fixture = UpNextFixture(children: ["Ava"])
            fixture.strand("Math", "Fractions", count: 5)
            fixture.strand("Language", "Nouns", count: 5)
            fixture.current("Ava", .math, "Fractions")
            fixture.current("Ava", .language, "Nouns")
            fixture.give("Ava", "Fractions-1", on: -1)
            fixture.give("Ava", "Nouns-1", on: languageGiven)
            return fixture
        }
        let up = UpNextException(kind: .moveUp, children: ["Ava"], subject: .math)
        func first(_ fixture: UpNextFixture) -> String? {
            var input = fixture.input
            UpNextException.apply([up], to: &input, calendar: calendar)
            return UpNextEngine.plan(input).today.picks.first?.lessonID
        }
        // Language waited five days: the move up gives her Math first.
        #expect(first(fixture(languageGiven: -5)) == "Fractions-2")
        // Language waited 20 days, past the 2 weeks: it goes first anyway.
        #expect(first(fixture(languageGiven: -20)) == "Nouns-2")
    }

    @Test("A case the teacher typed or said isn't marked as the assistant's")
    func typedIsTheTeachers() {
        let roster = [UpNextExceptionReading.Child(id: "1", words: ["Naomi"])]
        let form = UpNextExceptionReading.Form(names: ["Naomi"], weekday: "Wednesday")
        let read = UpNextExceptionReading.exception(from: form, roster: roster).exception
        #expect(read.children == ["1"])
        #expect(!read.fromNote && !read.isFromAssistant)
    }

    @Test("A suggestion saved announces itself, so an open page reads it again")
    func recordsOnlyAnnounce() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let ledger = UpNextLedger.inMemory().withRecords(in: context)
        let count = UpNextSpecialCaseFixtures.Counter()
        // Only those on the main thread: this test's own, as nothing else
        // runs there while it does; another suite's write may post elsewhere.
        let token = NotificationCenter.default.addObserver(
            forName: UpNextLedger.didWrite, object: nil, queue: nil
        ) { _ in
            if Thread.isMainThread { count.value.withLock { $0 += 1 } }
        }
        defer { NotificationCenter.default.removeObserver(token) }
        #expect(UpNextLedger.keepsRecordsOnly(UpNextLedger.suggestedExceptionsKey))
        ledger.saveSuggestion(UpNextException(kind: .moveUp, children: ["Ava"]))
        #expect(count.value.withLock { $0 } >= 1)
        #expect(ledger.suggestedExceptions.count == 1)
    }
}
