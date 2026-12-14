import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Before and after the Merged classes add-on (plan "Merged classes
/// add-on"): a notebook set up the old way (the guide's turn in the
/// adolescent room, Tuesday and Thursday 10:15–11:00) with the add-on never
/// set still plans the adolescents on those two days only, inside that time.
@Suite("Up next: merged classes before and after")
@MainActor
struct UpNextMergedClassesBeforeAfterTests {

    private static func day(_ number: Int) throws -> Date {
        try #require(AppCalendar.shared.date(from: DateComponents(year: 2026, month: 12, day: number)))
    }

    @Test("The current setup still plans the adolescents only Tuesday and Thursday, 10:15–11:00")
    func currentSettingsStillPlanTueThu1015Only() throws {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        TimetableService.makeStarterLanes(in: context)
        let fractions = (1...4).map { number in
            let lesson = CoreDataTestHelpers.seedLesson(
                in: context, name: "Fractions \(number)", area: "Math", sequence: "Fractions"
            )
            lesson.orderInSequence = Int64(number)
            return lesson
        }
        let upper = ["Ava", "Bea"].map {
            CoreDataTestHelpers.seedStudent(in: context, firstName: $0, lastName: "Upper", level: .upper)
        }
        let teens = ["Sara", "Tova", "Rina"].map {
            CoreDataTestHelpers.seedStudent(in: context, firstName: $0, lastName: "Older", level: .adolescent)
        }
        _ = PresentationFactory.makePresented(
            lesson: fractions[0], students: upper + teens,
            presentedAt: try CoreDataTestHelpers.day("2026-11-02"), context: context
        )
        let teenIDs = teens.compactMap { $0.id?.uuidString }
        UpNextClassDay.addAdolescentTurn(adolescentIDs: teenIDs, in: context)
        #expect(CoreDataTestHelpers.save(context))

        // The add-on never set: on, from the turn.
        let ledger = UpNextLedger.inMemory()
        let monday = try Self.day(14)
        let loaded = UpNextLoader(context: context, ledger: ledger).load(today: monday, settings: .standard)
        #expect(loaded.input.otherClass != nil)
        let result = UpNextEngine.plan(loaded.input)

        let teenSet = Set(teenIDs)
        let weekdays = AppCalendar.shared
        let days = [result.today] + result.preview
        var plannedOn: Set<Int> = []
        for day in days where day.picks.contains(where: { $0.children.contains(where: teenSet.contains) }) {
            plannedOn.insert(weekdays.component(.weekday, from: day.day))
        }
        #expect(!plannedOn.isEmpty)
        #expect(plannedOn.isSubset(of: [3, 5]), "Tuesday and Thursday only")

        let now = try #require(AppCalendar.shared.date(bySettingHour: 8, minute: 0, second: 0, of: monday))
        let list = UpNextRunningListBuilder.build(
            reading: (result, loaded), ledger: ledger, context: context, now: now, calendar: AppCalendar.shared
        )
        let upperTeens = Set(teenIDs.map { $0.uppercased() })
        let theirs = list.rows.filter { $0.children.contains(where: upperTeens.contains) }
        #expect(!theirs.isEmpty)
        for row in theirs {
            guard let index = row.timed.dayIndex else { continue }
            let weekday = weekdays.component(.weekday, from: list.days[index].day)
            #expect([3, 5].contains(weekday), "\(row.lessonName) on a Tuesday or Thursday")
            #expect(row.timed.start >= 615 && row.timed.end <= 660, "\(row.lessonName) inside 10:15–11:00")
        }
    }
}
