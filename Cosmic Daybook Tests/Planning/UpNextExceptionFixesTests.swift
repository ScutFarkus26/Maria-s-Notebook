import Foundation
import Testing
@testable import CosmicDaybook

/// Review fixes to Up next's exceptions (plan "Up next rules in Settings"):
/// two in a half day only in its half, entries a build can't read are kept,
/// Until a date can start later, the MCP tool's defaults, and How it plans
/// is in backups.
@Suite("Up next: exception fixes")
@MainActor
struct UpNextExceptionFixesTests {

    private let calendar = AppCalendar.shared

    private func weekday(_ date: Date) -> Int { calendar.component(.weekday, from: date) }

    // MARK: Two in a half day, by half

    @Test("Two in the afternoon allows the afternoon only")
    func byHalf() {
        let day = UpNextFixture.day(0)
        let afternoon = UpNextException(kind: .twoInHalf, children: ["ava"], weekday: weekday(day), part: .afternoon)
        #expect(UpNextException.mayDoubleUp([afternoon], on: day, in: .afternoon, calendar: calendar) == ["AVA"])
        #expect(UpNextException.mayDoubleUp([afternoon], on: day, in: .morning, calendar: calendar).isEmpty)
        // An older one saved for all day counts as the morning, as its words say.
        let allDay = UpNextException(kind: .twoInHalf, children: ["ava"], weekday: weekday(day), part: .allDay)
        #expect(UpNextException.mayDoubleUp([allDay], on: day, in: .morning, calendar: calendar) == ["AVA"])
        #expect(UpNextException.mayDoubleUp([allDay], on: day, in: .afternoon, calendar: calendar).isEmpty)
    }

    private static let monday = Date(timeIntervalSince1970: 1_797_000_000)

    private static func timingDay() -> UpNextTimingDay {
        var day = UpNextTimingDay(day: monday, start: 8 * 60 + 45, cleanUp: 15 * 60 + 15)
        day.classBlocks = [UpNextBusy(start: 11 * 60 + 30, end: 12 * 60 + 30, title: "Lunch")]
        return day
    }

    @Test("The timing rule lets the second lesson into the allowed half only")
    func timingByHalf() {
        let list = [
            UpNextTimingItem(id: "one", children: ["A"], length: 30),
            UpNextTimingItem(id: "two", children: ["A"], length: 30)
        ]
        var morning = Self.timingDay()
        morning.mayDoubleUp = [.morning: ["A"]]
        let allowed = UpNextTiming.schedule(list, days: [morning], nowMinute: nil)
        #expect(allowed.item("two")?.start == 9 * 60 + 15)

        var afternoon = Self.timingDay()
        afternoon.mayDoubleUp = [.afternoon: ["A"]]
        let kept = UpNextTiming.schedule(list, days: [afternoon], nowMinute: nil)
        #expect(kept.item("two")?.start == 12 * 60 + 30)
    }

    @Test("The sentence says which day and half")
    func twoInHalfWords() {
        let weekly = UpNextException(kind: .twoInHalf, children: ["A"], weekday: 4, part: .afternoon)
        #expect(weekly.what(names: { _ in "Naomi" }) == "may have two lessons on Wednesday afternoons")
        let oneDay = UpNextException(
            kind: .twoInHalf, children: ["A"], span: .oneDay, day: "2026-12-17", part: .morning
        )
        #expect(oneDay.what(names: { _ in "Naomi" }).hasPrefix("may have two lessons in the morning on "))
    }

    // MARK: Entries this build can't read

    @Test("An entry this build can't read is kept by save, remove and letting go")
    func undecodableKept() {
        let ledger = UpNextLedger.inMemory()
        let bogus = #"{"kind":"somethingNew","id":"X"}"#
        ledger.write(UpNextLedger.exceptionsKey, [bogus])
        let exception = UpNextException(kind: .keepWith, children: ["Ava", "Bea"])
        ledger.saveException(exception)
        #expect(ledger.read(UpNextLedger.exceptionsKey).contains(bogus))
        ledger.letGoOfOldExceptions(today: UpNextFixture.day(0), calendar: calendar)
        #expect(ledger.read(UpNextLedger.exceptionsKey).contains(bogus))
        ledger.removeException(id: exception.id)
        #expect(ledger.read(UpNextLedger.exceptionsKey) == [bogus])
        #expect(ledger.exceptions.isEmpty)
    }

    // MARK: Until a date, from a date

    @Test("Until a date with a start holds from that day to the last")
    func fromDate() {
        var exception = UpNextException(
            kind: .pauseSubject, children: ["Ava"], span: .untilDate,
            until: UpNextLedger.dayString(UpNextFixture.day(4)), subject: .math
        )
        exception.from = UpNextLedger.dayString(UpNextFixture.day(2))
        #expect(!exception.holds(on: UpNextFixture.day(1), calendar: calendar))
        #expect(exception.holds(on: UpNextFixture.day(2), calendar: calendar))
        #expect(exception.holds(on: UpNextFixture.day(4), calendar: calendar))
        #expect(!exception.holds(on: UpNextFixture.day(5), calendar: calendar))
        #expect(exception.isComplete)
        exception.from = UpNextLedger.dayString(UpNextFixture.day(6))
        #expect(!exception.isComplete)
    }

    @Test("An entry saved before the start day existed still reads")
    func oldEntryReads() throws {
        let json = #"{"id":"1","kind":"unavailable","children":["A"],"span":"untilDate","until":"2026-12-20","#
            + #""part":"allDay","fromNote":false}"#
        let read = try #require(UpNextLedger.exception(from: json))
        #expect(read.from == nil)
        #expect(read.until == "2026-12-20")
    }

    @Test("The reader fills the start from the sentence and drops a weekend day")
    func readerFrom() {
        let roster = [UpNextExceptionReading.Child(id: "1", words: ["Naomi"])]
        var form = UpNextExceptionReading.Form(names: ["Naomi"], span: "until_date", weekday: "Saturday")
        form.until = "2026-12-20"
        form.from = "2026-12-15"
        let read = UpNextExceptionReading.exception(from: form, roster: roster).exception
        #expect(read.span == .untilDate)
        #expect(read.from == "2026-12-15")
        #expect(read.weekday == nil)
    }

    // MARK: up_next_exceptions add

    private func add(_ arguments: [String: JSONValue], kind: UpNextException.Kind = .unavailable) throws
        -> UpNextException {
        try MCPNotebookTools.upNextException(
            from: arguments, kind: kind, children: ["A"], today: UpNextFixture.day(0)
        )
    }

    @Test("A date with no how_long is that one day")
    func mcpDateIsOneDay() throws {
        let exception = try add(["date": .string("2026-12-17")])
        #expect(exception.span == .oneDay)
        #expect(exception.day == "2026-12-17")
    }

    @Test("Two in a half day is the morning unless it says the afternoon")
    func mcpTwoInHalfMorning() throws {
        let exception = try add(["weekday": .string("Wednesday")], kind: .twoInHalf)
        #expect(exception.part == .morning)
        #expect(exception.weekday == 4)
    }

    @Test("Every week with no weekday is refused unless it says every school day")
    func mcpWeekdayNeeded() throws {
        #expect(throws: MCPToolError.self) { try add(["how_long": .string("every_week")]) }
        let every = try add(["how_long": .string("every_week"), "weekday": .string("every_school_day")])
        #expect(every.span == .everyWeek)
        #expect(every.weekday == nil)
        let apart = try MCPNotebookTools.upNextException(
            from: [:], kind: .keepApart, children: ["A", "B"], today: UpNextFixture.day(0)
        )
        #expect(apart.span == .everyWeek)
    }

    @Test("Saved as the builder saves it: fields the kind doesn't use are cleared")
    func mcpNormalized() throws {
        let exception = try add(
            ["date": .string("2026-12-17"), "weekday": .string("Monday"), "subject": .string("math"),
             "note": .string("  dentist  ")]
        )
        #expect(exception.subject == nil)
        #expect(exception.note == "dentist")
        #expect(exception.until == nil)
    }

    // MARK: Backups

    @Test("How it plans is carried in backups")
    func backedUp() {
        #expect(BackupPreferencesService.preferenceKeys.contains(UpNextSettingsStore.rulesKey))
        #expect(BackupPreferencesService.preferenceKeys.contains(UpNextSettingsStore.scheduleKey))
    }
}
