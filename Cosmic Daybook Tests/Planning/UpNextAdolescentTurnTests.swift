import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The adolescents' default time (plan "Adolescents in Up next"): added
/// once on a tap as the guide's turn in the adolescent room, Tuesday and
/// Thursday 10:15–11:00, and read by Up next as the days and the time the
/// adolescents are planned.
@Suite("Up next: the adolescents' time")
@MainActor
struct UpNextAdolescentTurnTests {

    private static func day(_ number: Int) throws -> Date {
        try #require(AppCalendar.shared.date(from: DateComponents(year: 2026, month: 12, day: number)))
    }

    @Test("The default time is added once, Tuesday and Thursday, taught by the guide")
    func addsOnce() throws {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        TimetableService.makeStarterLanes(in: context)
        let sara = CoreDataTestHelpers.seedStudent(in: context, firstName: "Sara", lastName: "Z", level: .adolescent)
        let ids = [try #require(sara.id?.uuidString)]
        #expect(!UpNextClassDay.offersAdolescentTurn(adolescentIDs: [], in: context), "no adolescents, no offer")
        #expect(UpNextClassDay.offersAdolescentTurn(adolescentIDs: ids, in: context))
        #expect(UpNextClassDay.addAdolescentTurn(adolescentIDs: ids, in: context) == 2)
        #expect(!UpNextClassDay.offersAdolescentTurn(adolescentIDs: ids, in: context))
        #expect(UpNextClassDay.addAdolescentTurn(adolescentIDs: ids, in: context) == 0)

        let room = try #require(UpNextClassDay.adolescentRoom(in: context))
        let blocks = TimetableService.blocks(of: room, in: context)
        #expect(Set(blocks.compactMap(\.weekday)) == [.tuesday, .thursday])
        #expect(blocks.allSatisfy { $0.startMinute == 615 && $0.lengthMinutes == 45 && $0.studentIDs == ids })
    }

    @Test("Up next reads the turn: the adolescent is on the line, picked on Tuesday, timed in the turn")
    func loaderReadsTheTurn() throws {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        TimetableService.makeStarterLanes(in: context)
        let ava = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava", lastName: "U", level: .upper)
        let sara = CoreDataTestHelpers.seedStudent(in: context, firstName: "Sara", lastName: "Z", level: .adolescent)
        let saraID = try #require(sara.id?.uuidString)
        UpNextClassDay.addAdolescentTurn(adolescentIDs: [saraID], in: context)
        #expect(CoreDataTestHelpers.save(context))

        // The Merged classes add-on, never set: on, because the notebook has
        // adolescents and the guide's turn in their room.
        let ledger = UpNextLedger.inMemory()
        let tuesday = try Self.day(15)
        let loaded = UpNextLoader(context: context, ledger: ledger).load(today: tuesday)
        #expect(loaded.input.children.map(\.isAdolescent) == [false, true], "upper children first")
        #expect(loaded.input.children.first?.id == ava.id?.uuidString)
        let other = try #require(loaded.input.otherClass)
        // 45 minutes hold three small groups.
        #expect(other.capacity[tuesday] == 3)
        #expect(other.capacity[try Self.day(17)] == 3)
        #expect(other.capacity[try Self.day(16)] == nil)
        #expect(other.subjects == [.math, .geometry])
        // The turn takes no half from the upper child.
        #expect(loaded.input.away[tuesday]?[.morning]?.contains(try #require(ava.id?.uuidString)) != true)

        let timing = UpNextTimingDays.days(from: tuesday, count: 1, ledger: ledger, in: context)
        #expect(timing.first?.lessonWindows.map(\.start) == [615])
        #expect(timing.first?.lessonWindows.first?.children == [saraID.uppercased()])
        #expect(timing.first?.otherClassOnlyInWindows == true)
        #expect(timing.first?.guideBusy.isEmpty == true)
    }

    @Test("The add-on's own times replace the turns, and off there is no window and no adolescent")
    func addOnTimesReplaceTurns() throws {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        TimetableService.makeStarterLanes(in: context)
        CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava", lastName: "U", level: .upper)
        let sara = CoreDataTestHelpers.seedStudent(in: context, firstName: "Sara", lastName: "Z", level: .adolescent)
        UpNextClassDay.addAdolescentTurn(adolescentIDs: [try #require(sara.id?.uuidString)], in: context)
        #expect(CoreDataTestHelpers.save(context))

        var settings = MergedClassesSettings()
        settings.times = [MergedClassesSettings.Time(weekday: "Wednesday", start: 13 * 60, length: 30)]
        let addOn = MergedClassesResolved(isOn: true, settings: settings)
        let loader = UpNextLoader(context: context, ledger: .inMemory())
        let loaded = loader.load(today: try Self.day(15), mergedClasses: addOn)
        let other = try #require(loaded.input.otherClass)
        #expect(other.capacity[try Self.day(15)] == nil, "Tuesday's turn no longer counts")
        #expect(other.capacity[try Self.day(16)] == 2)
        #expect(other.half[try Self.day(16)] == .afternoon)

        let wednesday = UpNextTimingDays.days(
            from: try Self.day(16), count: 1, ledger: .inMemory(), in: context, mergedClasses: addOn
        )
        #expect(wednesday.first?.lessonWindows.map(\.start) == [13 * 60])

        let off = loader.load(today: try Self.day(15), mergedClasses: .off)
        #expect(off.input.otherClass == nil)
        #expect(!off.input.children.contains { $0.isAdolescent })
        let offDays = UpNextTimingDays.days(
            from: try Self.day(15), count: 1, ledger: .inMemory(), in: context, mergedClasses: .off
        )
        #expect(offDays.first?.lessonWindows.allSatisfy { $0.children.isEmpty } == true)
        #expect(offDays.first?.otherClassOnlyInWindows == false)
        // Off, his turn there is a stretch he is away, not free lesson time.
        #expect(offDays.first?.guideBusy.contains { $0.start == 615 && $0.end == 660 } == true)
    }
}
