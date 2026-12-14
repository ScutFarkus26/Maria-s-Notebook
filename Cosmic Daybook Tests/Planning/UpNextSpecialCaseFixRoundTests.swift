import CoreData
import Foundation
import Synchronization
import Testing
@testable import CosmicDaybook

/// Review fixes to special cases (plan "Up next in three layers"):
/// two copies of one case read as one and are put back to one, a rewritten
/// entry keeps its place, the daily pass runs only where the picks are
/// added and never on half a download, and the 30 days to turn one back on
/// count from the day the pass ended it.
@Suite("Up next: special cases, one copy and the daily pass")
@MainActor
struct UpNextSpecialCaseCopiesTests {

    private let calendar = AppCalendar.shared
    private let key = UpNextLedger.exceptionsKey

    private func day(_ iso: String) throws -> Date { try CoreDataTestHelpers.day(iso) }

    private func entry(_ exception: UpNextException) throws -> String { try #require(UpNextLedger.entry(exception)) }

    // MARK: Two copies of one

    @Test("Two copies of one case read as one: an ended one, else the one kept earliest, in any order")
    func copiesReadAsOne() throws {
        let base = UpNextException(kind: .moveUp, children: ["A"])
        var early = base
        early.keptOn = "2026-12-14"
        var late = base
        late.keptOn = "2026-12-15"
        let other = UpNextException(kind: .keepApart, children: ["A", "B"])
        let unreadable = #"{"kind":"somethingNew","id":"X"}"#
        for order in [[early, late, other], [late, other, early], [other, early, late]] {
            let ledger = UpNextLedger.inMemory()
            ledger.write(key, try order.map(entry) + [unreadable])
            let read = ledger.exceptions
            #expect(read.count == 2)
            #expect(Set(read.map(\.id)) == [base.id, other.id])
            #expect(read.first { $0.id == base.id }?.keptOn == "2026-12-14")
            #expect(UpNextLedger.winningCopies(ledger.read(key)).contains(unreadable))
        }
        var ended = late
        ended.endedOn = "2026-12-16"
        let ledger = UpNextLedger.inMemory()
        ledger.write(key, [try entry(early), try entry(ended)])
        #expect(ledger.exceptions.map(\.endedOn) == ["2026-12-16"])
        // The same text twice reads once.
        ledger.write(key, [try entry(early), try entry(early)])
        #expect(ledger.exceptions.count == 1)
    }

    @Test("The daily pass puts two copies back to one, but keeps a copy it can't read whole")
    func passPutsCopiesBack() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let records = UpNextLedger.inMemory().withRecords(in: context)
        var early = UpNextException(kind: .keepApart, children: ["A", "B"])
        early.keptOn = "2026-12-14"
        var late = early
        late.keptOn = "2026-12-15"
        records.write(key, [try entry(late), try entry(early)])
        #expect(UpNextExceptionEnds.run(
            ledger: records, context: context, today: try day("2026-12-16"), calendar: calendar,
            firstDownloadPending: false
        ))
        #expect(records.read(key) == [try entry(early)])

        // A copy with a field this build doesn't know (a newer build's) stays.
        let newer = #"{"children":["A","B"],"fromNote":false,"id":""# + early.id
            + #"","kind":"keepApart","keptOn":"2026-12-20","part":"allDay","shade":"blue","span":"everyWeek"}"#
        let newerRead = try #require(UpNextLedger.exception(from: newer))
        #expect(!UpNextExceptionEnds.readsWhole(newer, as: newerRead))
        records.write(key, [try entry(early), newer])
        UpNextExceptionEnds.run(
            ledger: records, context: context, today: try day("2026-12-16"), calendar: calendar,
            firstDownloadPending: false
        )
        #expect(records.read(key) == [try entry(early), newer])
        #expect(records.exceptions.map(\.keptOn) == ["2026-12-14"])
    }

    // MARK: Its place

    @Test("A case the pass ends keeps its place among the records")
    func endedKeepsPlace() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let (ruth, lesson) = try UpNextSpecialCaseFixtures.seedRuth(in: context, given: "2026-11-04")
        let records = UpNextLedger.inMemory().withRecords(in: context)
        let first = UpNextException(kind: .keepApart, children: ["A", "B"], addedAt: try day("2026-11-01"))
        let middle = UpNextException(
            kind: .moveUp, children: [ruth], subject: .math, endsWhen: .lessonGiven, lessonID: lesson,
            addedAt: try day("2026-11-02")
        )
        let last = UpNextException(kind: .keepWith, children: ["C", "D"], addedAt: try day("2026-11-03"))
        for (second, exception) in [first, middle, last].enumerated() {
            records.saveException(exception)
            // Saved a second apart, so the order can't come down to a tie.
            let saved = try entry(exception)
            let record = UpNextMarkStore.records(key: key, in: context).first { $0.entry == saved }
            record?.createdAt = Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(second))
        }
        #expect(UpNextExceptionEnds.run(
            ledger: records, context: context, today: try day("2026-11-06"), calendar: calendar,
            firstDownloadPending: false
        ))
        // The records alone, in the order they read in.
        let order = UpNextMarkStore.entries(key: key, stored: [], in: context).compactMap(UpNextLedger.exception(from:))
        #expect(order.map(\.id) == [first.id, middle.id, last.id])
        #expect(order[1].endedOn == "2026-11-04")
    }

    // MARK: When the pass runs

    @Test("While the first download is under way the pass changes nothing")
    func waitsForFirstDownload() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let (ruth, lesson) = try UpNextSpecialCaseFixtures.seedRuth(in: context, given: "2026-11-04")
        let records = UpNextLedger.inMemory().withRecords(in: context)
        records.saveException(UpNextSpecialCaseFixtures.untilGiven(ruth, lesson, added: try day("2026-11-02")))
        #expect(CoreDataTestHelpers.save(context))
        let today = try day("2026-11-06")
        #expect(!UpNextExceptionEnds.run(
            ledger: records, context: context, today: today, calendar: calendar, firstDownloadPending: true
        ))
        #expect(records.exceptions.first?.endedOn == nil)
        #expect(UpNextExceptionEnds.run(
            ledger: records, context: context, today: today, calendar: calendar, firstDownloadPending: false
        ))
        #expect(records.exceptions.first?.endedOn == "2026-11-04")
    }

    @Test("Up next ends a case only on the device that adds the picks, never on a read-only look")
    func onlyTheWritingRefresh() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let (ruth, lesson) = try UpNextSpecialCaseFixtures.seedRuth(in: context, given: "2026-11-04")
        let ledger = UpNextLedger.inMemory()
        ledger.withRecords(in: context).saveException(
            UpNextSpecialCaseFixtures.untilGiven(ruth, lesson, added: try day("2026-11-02"))
        )
        #expect(CoreDataTestHelpers.save(context))
        let today = try day("2026-11-06")
        func ended() -> Bool { ledger.withRecords(in: context).exceptions.first?.endedOn != nil }
        func model(writes: Bool, pending: Bool = false) -> UpNextTodayModel {
            let made = UpNextTodayModel()
            made.ledger = ledger
            made.writesPicks = writes
            made.firstDownloadPending = { pending }
            return made
        }

        // A read-only look: the plain refresh, and the iPhone's or iPad's refresh.
        model(writes: true).refresh(context: context, now: today)
        model(writes: false).refreshIfNeeded(context: context, day: today, now: today)
        #expect(!ended())
        // The Mac while the first download is under way.
        model(writes: true, pending: true).refreshIfNeeded(context: context, day: today, now: today)
        #expect(!ended())
        // The Mac with an edit not yet saved: the pass waits for the next redraw.
        _ = CoreDataTestHelpers.seedLesson(in: context, name: "Unsaved", area: "Math", sequence: "Other")
        #expect(context.hasChanges)
        model(writes: true).refreshIfNeeded(context: context, day: today, now: today)
        let waited = !ended()
        #expect(waited)
        #expect(CoreDataTestHelpers.save(context))
        model(writes: true).refreshIfNeeded(context: context, day: today, now: today)
        #expect(ended())
    }

    @Test("Caught up reads her by her id in any case, and never counts her among the others")
    func caughtUpAnyCase() throws {
        var fixture = UpNextFixture(children: ["ava", "bea", "cai"])
        fixture.strand("Math", "Fractions", count: 5)
        for child in ["ava", "bea", "cai"] {
            fixture.current(child, .math, "Fractions")
            fixture.give(child, "Fractions-1", on: -8)
        }
        fixture.give("ava", "Fractions-2", on: -2)
        fixture.give("bea", "Fractions-2", on: -6)
        fixture.give("cai", "Fractions-2", on: -6)
        let context = try CoreDataTestHelpers.makeContext()
        let records = UpNextLedger.inMemory().withRecords(in: context)
        records.saveException(UpNextException(
            kind: .moveUp, children: ["AVA"], subject: .math, endsWhen: .caughtUp, addedAt: UpNextFixture.day(-4)
        ))
        #expect(UpNextExceptionEnds.run(
            ledger: records, context: context, today: UpNextFixture.day(0), calendar: calendar,
            input: fixture.input, firstDownloadPending: false
        ))
        #expect(records.exceptions.first?.endedOn == UpNextLedger.dayString(UpNextFixture.day(-2), calendar: calendar))
    }

    // MARK: Thirty days to turn it back on

    @Test("The 30 days count from the day the pass ended it, and it is never let go in that pass")
    func thirtyDaysFromThePass() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let (ruth, lesson) = try UpNextSpecialCaseFixtures.seedRuth(in: context, given: "2026-10-01")
        let records = UpNextLedger.inMemory().withRecords(in: context)
        records.saveException(UpNextSpecialCaseFixtures.untilGiven(ruth, lesson, added: try day("2026-09-28")))
        let today = try day("2026-11-15")
        #expect(UpNextExceptionEnds.run(
            ledger: records, context: context, today: today, calendar: calendar, firstDownloadPending: false
        ))
        let ended = try #require(records.exceptions.first)
        #expect(ended.endedOn == "2026-10-01")
        #expect(ended.endSeenOn == "2026-11-15")
        #expect(!ended.isLetGo(on: today, calendar: calendar))
        #expect(!ended.isLetGo(on: try day("2026-12-15"), calendar: calendar))
        #expect(ended.isLetGo(on: try day("2026-12-16"), calendar: calendar))
        // Turned off by hand (no day seen by the pass): 30 days from its last day, as before.
        var off = UpNextException(kind: .moveUp, children: ["A"], endedOn: "2026-10-01")
        #expect(off.isLetGo(on: today, calendar: calendar))
        // A day seen, but the case running again (its draft not saved yet): never let go.
        off.endedOn = nil
        off.endSeenOn = "2026-10-01"
        #expect(!off.isLetGo(on: today, calendar: calendar))
    }
}

/// What the special cases' tests share.
@MainActor
enum UpNextSpecialCaseFixtures {

    /// Counts notifications from any thread.
    nonisolated final class Counter: Sendable {
        let value = Mutex(0)
    }

    /// Ruth Stern and Long Division, given to her on `given`: their ids.
    static func seedRuth(in context: NSManagedObjectContext, given: String) throws -> (ruth: String, lesson: String) {
        let lesson = CoreDataTestHelpers.seedLesson(
            in: context, name: "Long Division", area: "Math", sequence: "Division"
        )
        let ruth = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ruth", lastName: "Stern", level: .upper)
        _ = PresentationFactory.makePresented(
            lesson: lesson, students: [ruth], presentedAt: try CoreDataTestHelpers.day(given), context: context
        )
        #expect(CoreDataTestHelpers.save(context))
        return (try #require(ruth.id?.uuidString), try #require(lesson.id?.uuidString))
    }

    /// Move up in Math for her until the lesson is given.
    static func untilGiven(_ ruth: String, _ lesson: String, added: Date) -> UpNextException {
        UpNextException(
            kind: .moveUp, children: [ruth], subject: .math, endsWhen: .lessonGiven, lessonID: lesson, addedAt: added
        )
    }
}
