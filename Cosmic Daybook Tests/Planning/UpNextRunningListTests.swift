import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Plan "Up next running list": a lesson's token, the list's order with new
/// lessons and pins, and what the ledger keeps for the list.
@Suite("Up next running list: order, pins and the ledger")
@MainActor
struct UpNextRunningListTests {
    private static let ava = "6E1C4F0A-0000-4000-8000-000000000001"
    private static let ben = "6E1C4F0A-0000-4000-8000-000000000002"
    private static let cal = "6E1C4F0A-0000-4000-8000-000000000003"
    private static let math = "6E1C4F0A-0000-4000-8000-0000000000A1"
    private static let lines = "6E1C4F0A-0000-4000-8000-0000000000A2"
    private static let words = "6E1C4F0A-0000-4000-8000-0000000000A3"
    private static let plan = "6E1C4F0A-0000-4000-8000-0000000000B1"

    private static func token(_ lesson: String, _ children: [String], plan: String? = nil) -> UpNextToken {
        UpNextToken(planID: plan, lessonID: lesson, children: children)
    }

    // MARK: - Tokens

    @Test("A token reads back what it wrote, upper-cased and sorted")
    func tokenRoundTrip() throws {
        let token = UpNextToken(planID: Self.plan.lowercased(), lessonID: Self.math, children: [Self.ben, Self.ava])
        let read = try #require(UpNextToken(token.text))
        #expect(read == token)
        #expect(read.children == [Self.ava, Self.ben])
        #expect(UpNextToken("nonsense") == nil)
        #expect(UpNextToken("-/\(Self.math)/")?.planID == nil)
    }

    @Test("A saved place survives the morning write turning a preview into a plan")
    func matchesAfterWrite() {
        let saved = [Self.token(Self.math, [Self.ava, Self.ben])]
        let now = [Self.token(Self.lines, [Self.cal]), Self.token(Self.math, [Self.ava, Self.ben], plan: Self.plan)]
        #expect(UpNextToken.match(saved, to: now) == [1])
    }

    @Test("A saved place survives a child taken off the group")
    func matchesAfterChildTakenOff() {
        let saved = [Self.token(Self.math, [Self.ava, Self.ben], plan: Self.plan)]
        let now = [Self.token(Self.math, [Self.ava], plan: Self.plan)]
        #expect(UpNextToken.match(saved, to: now) == [0])
        // Without a plan, by the most children in common.
        let groups = [Self.token(Self.math, [Self.cal]), Self.token(Self.math, [Self.ava])]
        #expect(UpNextToken.match([Self.token(Self.math, [Self.ava, Self.ben])], to: groups) == [1])
    }

    @Test("Two groups of the same lesson each keep their own place")
    func twoGroups() {
        let saved = [Self.token(Self.math, [Self.cal]), Self.token(Self.math, [Self.ava, Self.ben])]
        let now = [Self.token(Self.math, [Self.ava, Self.ben]), Self.token(Self.math, [Self.cal])]
        #expect(UpNextToken.match(saved, to: now) == [1, 0])
    }

    // MARK: - Order

    @Test("The saved order comes first; a new lesson goes after the one before it in the engine's order")
    func arrange() {
        let base = [
            Self.token(Self.math, [Self.ava]), Self.token(Self.lines, [Self.ben]), Self.token(Self.words, [Self.cal])
        ]
        // Danny put Lines first; Words is new this morning, after Lines in the engine's order.
        let saved = [Self.token(Self.lines, [Self.ben]), Self.token(Self.math, [Self.ava])]
        #expect(UpNextListOrder.arrange(base: base, saved: saved) == [1, 2, 0])
        // Nothing saved: the engine's order.
        #expect(UpNextListOrder.arrange(base: base, saved: []) == [0, 1, 2])
        // A new first lesson goes first.
        #expect(UpNextListOrder.arrange(base: base, saved: [base[2], base[1]]) == [0, 2, 1])
    }

    @Test("Claude's reorder puts the named lessons first and leaves a pinned one where it is")
    func reorderKeepsPins() {
        let list = (0..<4).map { Self.token(Self.math, ["C\($0)"]) }
        let result = UpNextListOrder.reorder(list, requested: [list[3], list[2]], pins: [list[1]])
        #expect(result == [list[3], list[1], list[2], list[0]])
    }

    @Test("A drag moves the dragged lesson; the other pinned lessons keep their places")
    func dragKeepsOtherPins() {
        let list = (0..<4).map { Self.token(Self.math, ["C\($0)"]) }
        // Drag the last to the top while the second is pinned.
        let moved = UpNextListOrder.move(list, from: IndexSet(integer: 3), to: 0, pins: [list[1]])
        #expect(moved == [list[3], list[1], list[0], list[2]])
        // Dragging the pinned one itself moves it.
        let pinMoved = UpNextListOrder.move(list, from: IndexSet(integer: 1), to: 4, pins: [list[1]])
        #expect(pinMoved == [list[0], list[2], list[3], list[1]])
    }

    // MARK: - The ledger

    @Test("Day times: the standard day, one day's change, and going back")
    func dayTimes() throws {
        let ledger = UpNextLedger.inMemory()
        let calendar = AppCalendar.shared
        let monday = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
        let tuesday = try #require(calendar.date(byAdding: .day, value: 1, to: monday))
        #expect(ledger.dayTimes(on: monday) == .standard)
        #expect(UpNextLedger.DayTimes.standard.start == 525)
        #expect(UpNextLedger.DayTimes.standard.cleanUp == 915)
        ledger.setDayTimes(UpNextLedger.DayTimes(start: 540, cleanUp: 870), on: monday, today: monday)
        #expect(ledger.dayTimes(on: monday) == UpNextLedger.DayTimes(start: 540, cleanUp: 870))
        #expect(ledger.dayTimes(on: tuesday) == .standard)
        ledger.setStandardDayTimes(UpNextLedger.DayTimes(start: 510, cleanUp: 900))
        #expect(ledger.dayTimes(on: tuesday).start == 510)
        ledger.setDayTimes(nil, on: monday, today: monday)
        #expect(ledger.dayTimes(on: monday).start == 510)
        // A later day's change forgets the days before it.
        ledger.setDayTimes(UpNextLedger.DayTimes(start: 600, cleanUp: 900), on: monday, today: monday)
        ledger.setDayTimes(UpNextLedger.DayTimes(start: 570, cleanUp: 900), on: tuesday, today: tuesday)
        #expect(!ledger.hasDayChange(on: monday))
        #expect(ledger.hasDayChange(on: tuesday))
    }

    @Test("Two devices writing a value at once both read the newer one, and the next write clears both")
    func twoDevices() {
        final class Box { var values: [String: [String]] = [:] }
        let box = Box()
        let ledger = UpNextLedger(read: { box.values[$0] ?? [] }, write: { box.values[$0] = $1 })
        let early = Date(timeIntervalSince1970: 1_000)
        let later = Date(timeIntervalSince1970: 2_000)
        // Each device wrote without seeing the other's: two live entries.
        let first = UpNextLedger.Stamped(stamp: UpNextLedger.stamp(later), scope: "*", value: "45")
        let second = UpNextLedger.Stamped(stamp: UpNextLedger.stamp(early), scope: "*", value: "20")
        box.values[UpNextLedger.lengthsKey] = [second.entry, first.entry]
        #expect(ledger.standardLength == 45)
        ledger.setStandardLength(25, now: Date(timeIntervalSince1970: 3_000))
        #expect(box.values[UpNextLedger.lengthsKey]?.count == 1)
        #expect(ledger.standardLength == 25)
    }

    @Test("Lesson lengths: set, read by any case, cleared, and kept within reason")
    func lengths() {
        let ledger = UpNextLedger.inMemory()
        #expect(ledger.length(ofLesson: Self.math) == 30)
        ledger.setLength(45, lessonID: Self.math.lowercased())
        #expect(ledger.length(ofLesson: Self.math) == 45)
        ledger.setLength(1_000, lessonID: Self.lines)
        #expect(ledger.length(ofLesson: Self.lines) == 180)
        ledger.setLength(nil, lessonID: Self.math)
        #expect(ledger.length(ofLesson: Self.math) == 30)
    }

    @Test("Order, pins, starts and moves read back")
    func listMarks() throws {
        let ledger = UpNextLedger.inMemory()
        let one = Self.token(Self.math, [Self.ava], plan: Self.plan)
        let two = Self.token(Self.lines, [Self.ben, Self.cal])
        ledger.setListOrder([two, one])
        #expect(ledger.listOrder == [two, one])
        ledger.setPinned(true, one)
        ledger.setPinned(true, Self.token(Self.math, [Self.ava, Self.ben], plan: Self.plan))
        #expect(ledger.pins.count == 1)
        ledger.setPinned(false, one)
        #expect(ledger.pins.isEmpty)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        ledger.setStarted(start, planID: Self.plan.lowercased(), now: start)
        #expect(ledger.started[Self.plan] == start)
        ledger.setStarted(nil, planID: Self.plan, now: start)
        #expect(ledger.started[Self.plan] == nil)
        let today = try #require(UpNextLedger.day(from: "2026-12-14"))
        ledger.setMoved(true, two, off: today, today: today)
        #expect(ledger.moved(on: today) == [two])
        ledger.setMoved(false, two, off: today, today: today)
        #expect(ledger.moved(on: today).isEmpty)
    }

    @Test("Notes for Claude keep text with bars in it, and an end date")
    func notes() throws {
        let ledger = UpNextLedger.inMemory()
        let added = try #require(UpNextLedger.day(from: "2026-12-10"))
        let ends = try #require(UpNextLedger.day(from: "2026-12-24"))
        let note = UpNextNote(id: "N1", added: added, ends: ends, text: "Dalia | Geometry in two weeks")
        ledger.addNote(note)
        ledger.addNote(UpNextNote(id: "N2", added: added, text: "Keep Avital and Noa busy."))
        #expect(ledger.notesForClaude.map(\.text) == ["Dalia | Geometry in two weeks", "Keep Avital and Noa busy."])
        #expect(ledger.notesForClaude.first?.ends == ends)
        #expect(note.hasEnded(by: try #require(UpNextLedger.day(from: "2026-12-25"))))
        #expect(!note.hasEnded(by: ends))
        #expect(ledger.removeNote(id: "n1"))
        #expect(!ledger.removeNote(id: "N1"))
        #expect(ledger.notesForClaude.map(\.id) == ["N2"])
    }

    @Test("The running list's keys are kept as records, so they sync and are backed up")
    func keptAsRecords() throws {
        for key in UpNextLedger.runningListKeys {
            #expect(UpNextLedger.keepsRecords(key))
        }
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        let ledger = UpNextLedger.inMemory().withRecords(in: context)
        ledger.addNote(UpNextNote(id: "N1", added: Date(), text: "A note"))
        let records = UpNextMarkStore.records(key: UpNextLedger.notesKey, in: context)
        #expect(records.count == 1)
        ledger.removeNote(id: "N1")
        #expect(ledger.notesForClaude.isEmpty)
    }
}
