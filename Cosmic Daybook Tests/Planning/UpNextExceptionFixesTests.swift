import CoreData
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

/// The daily pass (plan "Up next in three layers", step 5): an old entry
/// is left as it is, a case whose goal the notebook shows met ends on the
/// day the data shows with a fixed sentence, the same on every run, and an
/// entry this build can't read is kept.
@Suite("Up next: special cases end on their own")
@MainActor
struct UpNextSpecialCaseEndsTests {

    private let calendar = AppCalendar.shared

    private func entries(_ ledger: UpNextLedger, _ context: NSManagedObjectContext) -> [UpNextException] {
        ledger.withRecords(in: context).exceptions
    }

    private func day(_ iso: String) throws -> Date { try CoreDataTestHelpers.day(iso) }

    /// One daily pass on the day `iso`: whether it changed anything.
    private func run(_ ledger: UpNextLedger, _ context: NSManagedObjectContext, on iso: String) throws -> Bool {
        UpNextExceptionEnds.run(
            ledger: ledger, context: context, today: try day(iso), calendar: calendar, firstDownloadPending: false
        )
    }

    /// Ruth Stern ("Ruth S") and Long Division, given to her on `given`.
    private func seedRuth(
        in context: NSManagedObjectContext, given: String
    ) throws -> (ruth: String, lesson: String) {
        let lesson = CoreDataTestHelpers.seedLesson(
            in: context, name: "Long Division", area: "Math", sequence: "Division"
        )
        let ruth = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ruth", lastName: "Stern", level: .upper)
        _ = PresentationFactory.makePresented(
            lesson: lesson, students: [ruth], presentedAt: try day(given), context: context
        )
        #expect(CoreDataTestHelpers.save(context))
        let ruthID = try #require(ruth.id?.uuidString)
        let lessonID = try #require(lesson.id?.uuidString)
        return (ruthID, lessonID)
    }

    @Test("An entry with neither date is left as it is: no device stamps its own day on it")
    func oldEntryUntouched() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let ledger = UpNextLedger.inMemory()
        let legacy = UpNextException(kind: .keepApart, children: ["A", "B"])
        let added = UpNextException(kind: .moveUp, children: ["C"], addedAt: try day("2026-10-01"))
        ledger.withRecords(in: context).saveException(legacy)
        ledger.withRecords(in: context).saveException(added)
        let before = ledger.withRecords(in: context).read(UpNextLedger.exceptionsKey)
        #expect(try run(ledger, context, on: "2026-11-02") == false)
        #expect(try run(ledger, context, on: "2026-11-20") == false)
        #expect(ledger.withRecords(in: context).read(UpNextLedger.exceptionsKey) == before)
        #expect(entries(ledger, context).map(\.keptOn) == [nil, nil])
        #expect(entries(ledger, context).map(\.id) == [legacy.id, added.id])
    }

    @Test("An entry this build can't read, or can't read whole, is kept as it is")
    func unreadableKept() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let ledger = UpNextLedger.inMemory()
        let records = ledger.withRecords(in: context)
        let newer = #"{"children":["A"],"id":"N1","kind":"somethingNew","span":"everyWeek"}"#
        // A kind this build knows, with a field it doesn't and neither date:
        // stamping keptOn would drop the field, so it is left alone.
        let partly = #"{"children":["A","B"],"fromNote":false,"id":"N2","kind":"keepApart","#
            + #""part":"allDay","shade":"blue","span":"everyWeek"}"#
        let read = try #require(UpNextLedger.exception(from: partly))
        #expect(!UpNextExceptionEnds.readsWhole(partly, as: read))
        records.write(UpNextLedger.exceptionsKey, [newer, partly])
        #expect(try run(ledger, context, on: "2026-11-02") == false)
        #expect(records.read(UpNextLedger.exceptionsKey) == [newer, partly])
    }

    @Test("Until the lesson is given: it ends the day she had it, in a fixed sentence")
    func endsWhenGiven() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let (ruth, lesson) = try seedRuth(in: context, given: "2026-11-04")
        let ledger = UpNextLedger.inMemory()
        let moveUp = UpNextException(
            kind: .moveUp, children: [ruth], subject: .math, endsWhen: .lessonGiven, lessonID: lesson,
            addedAt: try day("2026-11-02")
        )
        ledger.withRecords(in: context).saveException(moveUp)
        #expect(try run(ledger, context, on: "2026-11-06"))
        let today = try day("2026-11-06")
        let ended = try #require(entries(ledger, context).first)
        #expect(ended.endedOn == "2026-11-04")
        #expect(ended.endedReason == "Ruth S had Long Division Nov 4")
        #expect(ended.endSeenOn == "2026-11-06")
        #expect(ended.hasEnded(before: today, calendar: calendar))
        // The same data gives the same entry: a second run changes nothing.
        #expect(try run(ledger, context, on: "2026-11-06") == false)
        #expect(entries(ledger, context).count == 1)
    }

    @Test("A lesson given before the case was added doesn't end it")
    func givenBeforeDoesNotEnd() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let (ruth, lesson) = try seedRuth(in: context, given: "2026-10-20")
        let ledger = UpNextLedger.inMemory()
        let pause = UpNextException(
            kind: .pauseSubject, children: [ruth], subject: .math, endsWhen: .lessonGiven, lessonID: lesson,
            addedAt: try day("2026-11-02")
        )
        ledger.withRecords(in: context).saveException(pause)
        #expect(try run(ledger, context, on: "2026-11-06") == false)
        #expect(entries(ledger, context).first?.endedOn == nil)
    }

    @Test("Until she's back in school: she is away through the day before attendance shows her here")
    func endsWhenBack() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let student = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ruth", lastName: "Stern", level: .upper)
        let ruthID = try #require(student.id)
        let absent = CoreDataTestHelpers.seedAttendance(in: context, studentID: ruthID, date: try day("2026-11-03"))
        absent.status = .absent
        let here = CoreDataTestHelpers.seedAttendance(in: context, studentID: ruthID, date: try day("2026-11-05"))
        here.status = .present
        #expect(CoreDataTestHelpers.save(context))
        let ledger = UpNextLedger.inMemory()
        let away = UpNextException(
            kind: .unavailable, children: [ruthID.uuidString], endsWhen: .backInSchool,
            addedAt: try day("2026-11-02")
        )
        ledger.withRecords(in: context).saveException(away)
        #expect(try run(ledger, context, on: "2026-11-06"))
        let ended = try #require(entries(ledger, context).first)
        #expect(ended.endedOn == "2026-11-04")
        #expect(ended.endedReason == "Ruth S was back Nov 5")
        let (lastAway, back) = (try day("2026-11-04"), try day("2026-11-05"))
        #expect(ended.holds(on: lastAway, calendar: calendar))
        #expect(ended.holds(on: back, calendar: calendar) == false)
    }

    @Test("Still need these? asks once the weeks have passed, of one that stays or waits on its own end")
    func checkIn() throws {
        let start = try day("2026-11-02")
        let before = try #require(calendar.date(byAdding: .day, value: 41, to: start))
        let due = try #require(calendar.date(byAdding: .day, value: 42, to: start))
        var kept = UpNextException(kind: .moveUp, children: ["A"], keptOn: "2026-11-02")
        #expect(!kept.needsCheckIn(today: before, weeks: 6, calendar: calendar))
        #expect(kept.needsCheckIn(today: due, weeks: 6, calendar: calendar))
        #expect(!kept.needsCheckIn(today: due, weeks: 0, calendar: calendar))
        // An end of its own that never comes: asked too.
        kept.endsWhen = .caughtUp
        #expect(kept.needsCheckIn(today: due, weeks: 6, calendar: calendar))
        // Turned off, or with a date to end it: never asked.
        kept.endedOn = "2026-11-03"
        #expect(!kept.needsCheckIn(today: due, weeks: 6, calendar: calendar))
        let until = UpNextException(
            kind: .pauseSubject, children: ["A"], span: .untilDate, until: "2027-06-01", subject: .math,
            keptOn: "2026-11-02"
        )
        #expect(!until.needsCheckIn(today: due, weeks: 6, calendar: calendar))
        // Neither date: the clock starts on the fixed day, on every device alike.
        let neither = UpNextException(kind: .moveUp, children: ["A"])
        let clock = try day(UpNextException.clockStartWithoutDates)
        let early = try #require(calendar.date(byAdding: .day, value: 41, to: clock))
        let late = try #require(calendar.date(byAdding: .day, value: 42, to: clock))
        #expect(!neither.needsCheckIn(today: early, weeks: 6, calendar: calendar))
        #expect(neither.needsCheckIn(today: late, weeks: 6, calendar: calendar))
    }
}
