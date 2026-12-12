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

        let tuesday = try Self.day(15)
        let loaded = UpNextLoader(context: context, ledger: .inMemory()).load(today: tuesday)
        #expect(loaded.input.children.map(\.isAdolescent) == [false, true], "upper children first")
        #expect(loaded.input.children.first?.id == ava.id?.uuidString)
        #expect(loaded.input.adolescentTurnDays.contains(tuesday))
        #expect(loaded.input.adolescentTurnDays.contains(try Self.day(17)))
        #expect(!loaded.input.adolescentTurnDays.contains(try Self.day(16)))
        // The turn takes no half from the upper child.
        #expect(loaded.input.away[tuesday]?[.morning]?.contains(try #require(ava.id?.uuidString)) != true)

        let timing = UpNextTimingDays.days(from: tuesday, count: 1, ledger: .inMemory(), in: context)
        #expect(timing.first?.lessonWindows.map(\.start) == [615])
        #expect(timing.first?.lessonWindows.first?.children == [saraID.uppercased()])
        #expect(timing.first?.guideBusy.isEmpty == true)
    }
}
