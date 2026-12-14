import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Covers reading the notebook into the Up next line and the morning write:
/// only upper elementary children, strands from the record, today's picks as
/// ordinary planned presentations written once, and no existing plan touched.
@Suite("Up next loader and morning write")
@MainActor
struct UpNextWriterTests {

    private struct Fixture {
        let context: NSManagedObjectContext
        let ledger: UpNextLedger
        let today: Date
        let fractions: [CDLesson]
        let lines: [CDLesson]
        let children: [CDStudent]
        let adolescent: CDStudent
    }

    private func seed() throws -> Fixture {
        let context = try CoreDataTestHelpers.makeContext()
        func lessons(_ area: String, _ sequence: String) -> [CDLesson] {
            (1...3).map { number in
                let lesson = CoreDataTestHelpers.seedLesson(
                    in: context, name: "\(sequence) \(number)", area: area, sequence: sequence
                )
                lesson.orderInSequence = Int64(number)
                return lesson
            }
        }
        let fractions = lessons("Math", "Fractions")
        let lines = lessons("Geometry", "Lines")
        let children = ["Ava", "Bea", "Cai"].map {
            CoreDataTestHelpers.seedStudent(in: context, firstName: $0, lastName: "Upper", level: .upper)
        }
        let adolescent = CoreDataTestHelpers.seedStudent(
            in: context, firstName: "Dina", lastName: "Older", level: .adolescent
        )
        _ = PresentationFactory.makePresented(
            lesson: fractions[0], students: children + [adolescent],
            presentedAt: try CoreDataTestHelpers.day("2026-11-02"), context: context
        )
        #expect(CoreDataTestHelpers.save(context))
        return Fixture(
            context: context, ledger: .inMemory(), today: try CoreDataTestHelpers.day("2026-11-30"),
            fractions: fractions, lines: lines, children: children, adolescent: adolescent
        )
    }

    private func loader(_ fixture: Fixture) -> UpNextLoader {
        UpNextLoader(context: fixture.context, ledger: fixture.ledger)
    }

    private func id(_ object: CDLesson) -> String { object.id?.uuidString ?? "" }

    @Test("Upper elementary children are in the line, then the adolescents, with the strand of their latest lesson")
    func loadsTheLine() throws {
        let fixture = try seed()
        // The adolescents are on the line only with the Merged classes add-on on.
        MergedClassesAddOn.setEnabled(true, in: fixture.ledger.addOnStore)
        let loaded = loader(fixture).load(today: fixture.today)

        #expect(loaded.isSchoolDay)
        #expect(loaded.input.children.map(\.name) == ["Ava U", "Bea U", "Cai U", "Dina O"])
        #expect(loaded.input.children.map(\.isAdolescent) == [false, false, false, true])
        #expect(loader(fixture).load(today: fixture.today, mergedClasses: .off).input.children.count == 3)
        let ava = try #require(fixture.children[0].id?.uuidString)
        #expect(loaded.input.currentStrands[ava]?[.math] == [UpNextStrand(area: "Math", sequence: "Fractions")])
        // No Geometry yet: Danny picks it.
        #expect(loaded.input.currentStrands[ava]?[.geometry] == nil)
        #expect(loaded.input.strandLessons[UpNextStrand(area: "Math", sequence: "Fractions")]
            == fixture.fractions.map(id))
    }

    @Test("A strand Danny picks wins, and a lesson marked Not a lesson is skipped")
    func picksAndNotALesson() throws {
        let fixture = try seed()
        let ava = try #require(fixture.children[0].id?.uuidString)
        let lines = UpNextStrand(area: "Geometry", sequence: "Lines")
        fixture.ledger.setStrands([lines], subject: .geometry, for: ava)
        fixture.ledger.setNotALesson(true, lessonID: id(fixture.lines[0]))

        let loaded = loader(fixture).load(today: fixture.today)
        let result = UpNextEngine.plan(loaded.input)

        #expect(loaded.input.currentStrands[ava]?[.geometry] == [lines])
        // Her group's Math takes today; Lines 2 (not the skipped Lines 1) follows in the week.
        let week = ([result.today] + result.preview).flatMap(\.picks)
        #expect(week.contains { $0.lessonID == id(fixture.lines[1]) && $0.children == [ava] })
        #expect(!week.contains { $0.lessonID == id(fixture.lines[0]) })
    }

    @Test("The morning write adds today's picks once, as planned presentations")
    func writesOnce() throws {
        let fixture = try seed()
        let writer = UpNextWriter(context: fixture.context, ledger: fixture.ledger, writesPicks: true)
        let loaded = loader(fixture).load(today: fixture.today)
        let result = UpNextEngine.plan(loaded.input)
        #expect(result.today.picks.map(\.lessonID) == [id(fixture.fractions[1])])

        let written = try #require(writer.writeToday(result, loaded: loaded))
        #expect(written.count == 1)
        let planID = try #require(UUID(uuidString: written[0]))
        let plan = try #require(PresentationRepository(context: fixture.context).fetchLessonAssignment(id: planID))
        #expect(plan.state == .scheduled)
        #expect(plan.lessonID == id(fixture.fractions[1]))
        #expect(Set(plan.studentIDs) == Set(fixture.children.compactMap { $0.id?.uuidString }))
        #expect(plan.scheduledFor.map { AppCalendar.shared.isDate($0, inSameDayAs: fixture.today) } == true)

        // A redraw reads its own plan back, adds nothing and writes nothing.
        let again = loader(fixture).load(today: fixture.today)
        #expect(again.input.todayWritten)
        #expect(!writer.needsWrite(again))
        let redrawn = UpNextEngine.plan(again.input)
        #expect(redrawn.today.picks.map(\.planID) == [written[0]])
        #expect(redrawn.today.picks.first?.isTarget == false)
    }

    @Test("An earlier plan nobody recorded is left exactly where it was")
    func neverTouchesAnUnrecordedPlan() throws {
        let fixture = try seed()
        let ava = try #require(fixture.children[0].id)
        let old = PresentationFactory.makeDraft(
            lessonID: try #require(fixture.fractions[1].id), studentIDs: [ava], context: fixture.context
        )
        let oldDay = try CoreDataTestHelpers.day("2026-11-25")
        old.schedule(onDay: oldDay)
        #expect(CoreDataTestHelpers.save(fixture.context))

        let loaded = loader(fixture).load(today: fixture.today)
        let result = UpNextEngine.plan(loaded.input)
        UpNextWriter(context: fixture.context, ledger: fixture.ledger, writesPicks: true).writeToday(result, loaded: loaded)

        #expect(old.state == .scheduled)
        #expect(old.scheduledFor.map { AppCalendar.shared.isDate($0, inSameDayAs: oldDay) } == true)
        #expect(old.studentIDs == [ava.uuidString])
        // Ava waits in Math for Danny's answer; the others still get theirs.
        #expect(result.today.picks.first?.children.contains(ava.uuidString) == false)
        #expect(result.grid[ava.uuidString]?[.math] == .notRecorded(oldDay))
    }

    @Test("The morning write brings the lesson out of the Inbox for the children it picked")
    func writeTakesFromTheInbox() throws {
        let fixture = try seed()
        let ids = fixture.children.compactMap(\.id)
        let lessonID = try #require(fixture.fractions[1].id)
        let dina = try #require(fixture.adolescent.id)
        let avaReady = PresentationFactory.makeDraft(lessonID: lessonID, studentIDs: [ids[0]], context: fixture.context)
        let beaReady = PresentationFactory.makeDraft(
            lessonID: lessonID, studentIDs: [ids[1], dina], context: fixture.context
        )
        #expect(CoreDataTestHelpers.save(fixture.context))

        let loaded = loader(fixture).load(today: fixture.today)
        #expect(loaded.input.ready[ids[0].uuidString] == [lessonID.uuidString])
        let result = UpNextEngine.plan(loaded.input)
        let written = try #require(
            UpNextWriter(context: fixture.context, ledger: fixture.ledger, writesPicks: true)
                .writeToday(result, loaded: loaded)
        )

        // Ava's Inbox plan is today's plan now, with Bea and Cai on it.
        #expect(written == [try #require(avaReady.id?.uuidString)])
        #expect(avaReady.scheduledFor.map { AppCalendar.shared.isDate($0, inSameDayAs: fixture.today) } == true)
        #expect(Set(avaReady.studentIDs) == Set(ids.map(\.uuidString)))
        // Dina isn't in the line: she stays ready in the Inbox.
        #expect(beaReady.studentIDs == [dina.uuidString])
        #expect(beaReady.scheduledFor == nil)
    }

    @Test("Mark ready puts the lesson in the Inbox once, for the children not ready yet")
    func markReady() throws {
        let fixture = try seed()
        let ids = fixture.children.compactMap(\.id)
        let lessonID = try #require(fixture.lines[1].id)

        let first = try UpNextReadyWriter.markReady(
            lessonID: lessonID, children: [ids[0], ids[1]], context: fixture.context
        )
        let plan = try #require(first.plan)
        #expect(plan.scheduledFor == nil)
        #expect(!plan.isGiven)
        #expect(Set(plan.studentIDs) == Set([ids[0], ids[1]].map(\.uuidString)))
        #expect(first.already.isEmpty)

        let again = try UpNextReadyWriter.markReady(
            lessonID: lessonID, children: [ids[1], ids[2]], context: fixture.context
        )
        #expect(again.already == [ids[1]])
        #expect(again.plan?.studentIDs == [ids[2].uuidString])

        let loaded = loader(fixture).load(today: fixture.today)
        #expect(loaded.input.ready[ids[2].uuidString] == [lessonID.uuidString])
    }

    @Test("Only the Mac adds picks: iPhone and iPad never do")
    func onlyTheMacWrites() {
        #if os(macOS)
        #expect(UpNextWriter.writesOnThisDevice)
        #else
        #expect(!UpNextWriter.writesOnThisDevice)
        #endif
    }

    @Test("A device that doesn't write adds no plan and leaves the day unmarked")
    func nonWritingDeviceAddsNothing() throws {
        let fixture = try seed()
        let writer = UpNextWriter(context: fixture.context, ledger: fixture.ledger, writesPicks: false)
        let loaded = loader(fixture).load(today: fixture.today)
        let result = UpNextEngine.plan(loaded.input)
        #expect(!result.today.picks.isEmpty)

        #expect(!writer.needsWrite(loaded))
        #expect(writer.writeToday(result, loaded: loaded) == [])
        let plans = fixture.context.safeFetch(CDFetchRequest(CDLessonAssignment.self)).filter { !$0.isPresented }
        #expect(plans.isEmpty)
        #expect(fixture.ledger.written(on: fixture.today) == nil)
    }
}

/// Covers the trial's key-value ledger.
@Suite("Up next ledger")
struct UpNextLedgerTests {

    @Test("Strand picks round-trip, and an empty pick means no strand")
    func strandPicks() {
        let ledger = UpNextLedger.inMemory()
        let lines = UpNextStrand(area: "Geometry", sequence: "Lines")
        ledger.setStrands([lines], subject: .geometry, for: "ava")
        ledger.setStrands([], subject: .biology, for: "ava")

        let picks = ledger.strandPicks(for: "ava")
        #expect(picks[.geometry] == [lines])
        #expect(picks[.biology] == [])
        #expect(picks[.math] == nil)
    }

    @Test("Not ready marks are dated facts: the same day twice is one mark")
    func notReadyMarks() throws {
        let ledger = UpNextLedger.inMemory()
        let monday = try #require(UpNextLedger.day(from: "2026-11-30"))
        let tuesday = try #require(UpNextLedger.day(from: "2026-12-01"))
        ledger.markNotReady(childID: "ava", lessonID: "L", on: monday)
        ledger.markNotReady(childID: "ava", lessonID: "L", on: monday)
        ledger.markNotReady(childID: "ava", lessonID: "L", on: tuesday)

        #expect(ledger.notReady(for: "ava")["L"] == [monday, tuesday])
        ledger.clearNotReady(childID: "ava", lessonID: "L")
        #expect(ledger.notReady(for: "ava").isEmpty)
    }

    @Test("A hold keeps its first day; the morning write marks the day")
    func holdsAndWritten() throws {
        let ledger = UpNextLedger.inMemory()
        let monday = try #require(UpNextLedger.day(from: "2026-11-30"))
        let tuesday = try #require(UpNextLedger.day(from: "2026-12-01"))
        ledger.recordHolds(["ava|L"], postponed: ["L|ava,bea"], on: monday)
        ledger.recordHolds(["ava|L"], postponed: ["L|ava,bea"], on: tuesday)

        #expect(ledger.heldSince["ava|L"] == monday)
        #expect(ledger.postponed["L|ava,bea"] == [monday, tuesday])
        #expect(ledger.written(on: monday) == nil)
        ledger.setWritten([], on: monday)
        #expect(ledger.written(on: monday) == [])
    }
}
