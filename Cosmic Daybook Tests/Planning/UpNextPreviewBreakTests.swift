import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Bug hunt 2026-12-15: on the last day before a break the line previewed the
/// next four weekdays, all days off, so Ready for the first day back and the
/// day-ahead preview showed no lessons.
@MainActor
@Suite("Up next preview across a break")
struct UpNextPreviewBreakTests {

    @Test("The last day before a break previews the first school days back")
    func previewJumpsBreak() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let calendar = AppCalendar.shared
        // Friday 2026-12-18; the break runs through Friday 2027-01-01.
        let friday = try CoreDataTestHelpers.day("2026-12-18")
        var cursor = friday
        while true {
            cursor = try #require(calendar.date(byAdding: .day, value: 1, to: cursor))
            if cursor >= (try CoreDataTestHelpers.day("2027-01-02")) { break }
            guard !calendar.isDateInWeekend(cursor) else { continue }
            let off = CDNonSchoolDay(context: context)
            off.date = cursor
        }
        try context.save()

        let loader = UpNextLoader(context: context, ledger: .inMemory())
        let window = loader.previewWindow(after: friday)
        #expect(window.first == (try CoreDataTestHelpers.day("2027-01-04")))
        #expect(window.count == UpNextLoader.previewWeekdays)

        // An ordinary week is unchanged.
        let monday = try CoreDataTestHelpers.day("2026-12-14")
        #expect(loader.previewWindow(after: monday) == loader.weekdays(after: monday, count: UpNextLoader.previewWeekdays))
    }
}
