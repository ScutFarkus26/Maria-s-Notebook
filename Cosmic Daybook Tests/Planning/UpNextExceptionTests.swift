import Foundation
import Testing
@testable import CosmicDaybook

/// Exceptions (plan "Up next rules in Settings", step 3): when they hold,
/// what they do to the planner, how they're kept, and how the type-or-say
/// box reads a sentence into one.
@Suite("Up next: exceptions")
struct UpNextExceptionTests {

    private let calendar = AppCalendar.shared

    private func weekday(_ date: Date) -> Int { calendar.component(.weekday, from: date) }

    // MARK: When it holds

    @Test("Every week on a weekday holds on that weekday only")
    func weekly() {
        let day = UpNextFixture.day(0)
        let other = UpNextFixture.day(1)
        let exception = UpNextException(kind: .unavailable, children: ["Ava"], weekday: weekday(day))
        #expect(exception.holds(on: day, calendar: calendar))
        #expect(!exception.holds(on: other, calendar: calendar))
    }

    @Test("One day holds that day; until a date stops after it")
    func oneDayAndUntil() {
        let day = UpNextFixture.day(0)
        let oneDay = UpNextException(
            kind: .unavailable, children: ["Ava"], span: .oneDay, day: UpNextLedger.dayString(day)
        )
        #expect(oneDay.holds(on: day, calendar: calendar))
        #expect(!oneDay.holds(on: UpNextFixture.day(7), calendar: calendar))
        let until = UpNextException(
            kind: .pauseSubject, children: ["Ava"], span: .untilDate,
            until: UpNextLedger.dayString(UpNextFixture.day(2)), subject: .math
        )
        #expect(until.holds(on: UpNextFixture.day(2), calendar: calendar))
        #expect(!until.holds(on: UpNextFixture.day(3), calendar: calendar))
    }

    @Test("Turned off, it ends; kept 30 days; turned back on, it holds again")
    func endedAndBack() {
        let today = UpNextFixture.day(0)
        var exception = UpNextException(kind: .keepApart, children: ["Ava", "Bea"])
        exception.endedOn = UpNextLedger.dayString(UpNextFixture.day(-1))
        #expect(exception.hasEnded(before: today, calendar: calendar))
        #expect(!exception.holds(on: today, calendar: calendar))
        #expect(!exception.isLetGo(on: today, calendar: calendar))
        #expect(exception.isLetGo(on: UpNextFixture.day(40), calendar: calendar))
        #expect(exception.turnedBackOn(today: today, calendar: calendar)?.holds(on: today, calendar: calendar) == true)
    }

    @Test("A one-day absence whose day has passed isn't turned back on as every day")
    func lapsedOneDay() {
        let today = UpNextFixture.day(0)
        let dentist = UpNextException(
            kind: .unavailable, children: ["Ava"], span: .oneDay, day: UpNextLedger.dayString(UpNextFixture.day(-3))
        )
        #expect(dentist.turnedBackOn(today: today, calendar: calendar) == nil)
        let weekly = UpNextException(
            kind: .unavailable, children: ["Ava"], span: .untilDate, weekday: weekday(today),
            until: UpNextLedger.dayString(UpNextFixture.day(-1))
        )
        let back = weekly.turnedBackOn(today: today, calendar: calendar)
        #expect(back?.span == .everyWeek)
        #expect(back?.holds(on: today, calendar: calendar) == true)
        #expect(back?.holds(on: UpNextFixture.day(1), calendar: calendar) == false)
    }

    @Test("Turned off early, it goes back on with its own end")
    func offEarly() {
        let today = UpNextFixture.day(0)
        var until = UpNextException(
            kind: .pauseSubject, children: ["Ava"], span: .untilDate,
            until: UpNextLedger.dayString(UpNextFixture.day(5)), subject: .math
        )
        until.endedOn = UpNextLedger.dayString(UpNextFixture.day(-1))
        let back = until.turnedBackOn(today: today, calendar: calendar)
        #expect(back?.span == .untilDate)
        #expect(back?.endedOn == nil)
    }

    @Test("A child allowed two in a half isn't asked about it")
    func halfDayAskSkips() {
        let plans: [(lessonName: String, children: Set<String>)] = [
            ("Homophones", ["AVA", "BEA"]), ("Fractions", ["AVA", "BEA"])
        ]
        let names = ["AVA": "Ava", "BEA": "Bea"]
        let asked = UpNextHalfDayCheck.question(
            planning: "Nouns", children: ["AVA", "BEA"], plansThatDay: plans, names: names, allowed: ["AVA"]
        )
        #expect(asked?.contains("Bea") == true)
        #expect(asked?.contains("Ava") == false)
        #expect(UpNextHalfDayCheck.question(
            planning: "Nouns", children: ["AVA"], plansThatDay: plans, names: names, allowed: ["AVA"]
        ) == nil)
    }

    @Test("A pair needs two children, a pause needs a subject")
    func complete() {
        #expect(!UpNextException(kind: .keepWith, children: ["Ava"]).isComplete)
        #expect(UpNextException(kind: .keepWith, children: ["Ava", "Bea"]).isComplete)
        #expect(!UpNextException(kind: .pauseSubject, children: ["Ava"]).isComplete)
    }

    // MARK: The planner

    @Test("Not available all day is absent; a pause rests the subject; apart is a pair")
    func applied() {
        var fixture = UpNextFixture(children: ["Ava", "Bea", "Cai"])
        let today = fixture.input.today
        let exceptions = [
            UpNextException(kind: .unavailable, children: ["Ava"], weekday: weekday(today)),
            UpNextException(kind: .pauseSubject, children: ["Bea"], subject: .math),
            UpNextException(kind: .keepApart, children: ["Bea", "Cai"]),
            UpNextException(kind: .unavailable, children: ["Cai"], weekday: weekday(today), part: .afternoon)
        ]
        UpNextException.apply(exceptions, to: &fixture.input, calendar: calendar)
        #expect(fixture.input.absent[today]?.contains("Ava") == true)
        #expect(fixture.input.resting["Bea"]?.contains(.math) == true)
        #expect(fixture.input.pairs.contains(UpNextPair(.apart, "Bea", "Cai")))
        #expect(fixture.input.away[today]?[.afternoon]?.contains("Cai") == true)
        UpNextException.apply(
            [UpNextException(kind: .twoInHalf, children: ["Ava"], weekday: weekday(today), part: .morning)],
            to: &fixture.input, calendar: calendar
        )
        #expect(fixture.input.mayDoubleUp[today] == ["AVA"])
    }

    @Test("A child away all day gets no lesson that day")
    func plannerHonors() {
        var fixture = UpNextFixture(children: ["Ava", "Bea"])
        fixture.strand("Math", "Fractions", count: 3)
        fixture.current("Ava", .math, "Fractions")
        fixture.current("Bea", .math, "Fractions")
        let exception = UpNextException(kind: .unavailable, children: ["Ava"], weekday: weekday(fixture.input.today))
        UpNextException.apply([exception], to: &fixture.input, calendar: calendar)
        let picks = UpNextEngine.plan(fixture.input).today.picks
        #expect(!picks.contains { $0.children.contains("Ava") })
    }

    @Test("Two in a half day reaches the timing rule for that day only")
    func doubleUp() {
        let day = UpNextFixture.day(0)
        let exception = UpNextException(kind: .twoInHalf, children: ["ava"], weekday: weekday(day), part: .morning)
        #expect(UpNextException.mayDoubleUp([exception], on: day, calendar: calendar) == ["AVA"])
        #expect(UpNextException.mayDoubleUp([exception], on: UpNextFixture.day(1), calendar: calendar).isEmpty)
    }

    // MARK: Kept as Up next marks

    @Test("Saved, changed and removed in the ledger")
    func ledger() {
        let ledger = UpNextLedger.inMemory()
        var exception = UpNextException(kind: .keepWith, children: ["Ava", "Bea"], note: "friends")
        ledger.saveException(exception)
        #expect(ledger.exceptions == [exception])
        exception.note = "reading buddies"
        ledger.saveException(exception)
        #expect(ledger.exceptions.map(\.note) == ["reading buddies"])
        ledger.removeException(id: exception.id)
        #expect(ledger.exceptions.isEmpty)
    }

    @Test("The sentence says it plainly")
    func sentence() {
        let exception = UpNextException(
            kind: .unavailable, children: ["A"], weekday: 4, part: .afternoon, note: "OT"
        )
        let line = exception.sentence(names: { _ in "Naomi" }, today: UpNextFixture.day(0))
        #expect(line == "Naomi isn't available on Wednesday afternoons (OT), every week.")
    }

    // MARK: Reading a sentence

    private let roster = [
        UpNextExceptionReading.Child(id: "1", words: ["Naomi", "Levy"]),
        UpNextExceptionReading.Child(id: "2", words: ["Leah", "Stern"]),
        UpNextExceptionReading.Child(id: "3", words: ["Leah", "Adler"])
    ]

    @Test("The app matches names: one fits, two ask which, none is said")
    func names() {
        #expect(UpNextExceptionReading.children(named: "naomi", in: roster) == ["1"])
        #expect(UpNextExceptionReading.children(named: "Leah", in: roster) == ["2", "3"])
        #expect(UpNextExceptionReading.children(named: "Leah A", in: roster) == ["3"])
        let form = UpNextExceptionReading.Form(kind: "keep_apart", names: ["Leah", "Zoe"])
        let read = UpNextExceptionReading.exception(from: form, roster: roster)
        #expect(read.questions.map(\.name) == ["Leah"])
        #expect(read.unknown == ["Zoe"])
        #expect(read.exception.kind == .keepApart)
        #expect(!read.exception.fromNote)
    }

    @Test("A filled form becomes the exception")
    func form() {
        let form = UpNextExceptionReading.Form(
            kind: "unavailable", names: ["Naomi"], span: "every_week", weekday: "Wednesday", part: "afternoon",
            note: "OT"
        )
        let read = UpNextExceptionReading.exception(from: form, roster: roster)
        #expect(read.exception.children == ["1"])
        #expect(read.exception.weekday == 4)
        #expect(read.exception.part == .afternoon)
        #expect(read.exception.note == "OT")
        #expect(read.questions.isEmpty && read.unknown.isEmpty)
    }

    @Test("A one-day form without a good date falls back to every week")
    func badDate() {
        let form = UpNextExceptionReading.Form(names: ["Naomi"], span: "one_day", date: "next tuesday")
        #expect(UpNextExceptionReading.exception(from: form, roster: roster).exception.span == .everyWeek)
    }

    @Test("Without Apple Intelligence, plain word-spotting fills what it can")
    func guess() {
        let form = UpNextExceptionReading.guess(
            from: "Naomi is out Wednesday afternoons", roster: roster, today: UpNextFixture.day(0)
        )
        #expect(form.names == ["Naomi"])
        #expect(form.weekday == "Wednesday")
        #expect(form.part == "afternoon")
        #expect(form.kind == "unavailable")
        let apart = UpNextExceptionReading.guess(
            from: "keep Naomi and Leah apart", roster: roster, today: UpNextFixture.day(0)
        )
        #expect(apart.kind == "keep_apart")
    }
}
