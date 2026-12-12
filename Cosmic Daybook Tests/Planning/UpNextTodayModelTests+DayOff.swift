import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// The Up next page on a weekend (2026-12-12, build 064): the list showed
/// "Nothing up next" because a day off planned nothing at all. The page now
/// reads the next school day on, and writes nothing for it.
extension UpNextTodayModelTests {

    @Test("On a Saturday the Up next page shows Monday's lessons and writes nothing")
    func dayOffLooksAhead() throws {
        let fixture = try seed()
        let saturday = try CoreDataTestHelpers.day("2026-11-28")
        fixture.model.looksAheadOnDaysOff = true
        fixture.model.refresh(context: fixture.context, now: saturday)

        #expect(fixture.model.loaded?.input.today == fixture.today)
        #expect(fixture.model.result?.today.picks.isEmpty == false)
        #expect(fixture.model.waitingOnMac == nil)
        let plans = fixture.context.safeFetch(CDFetchRequest(CDLessonAssignment.self)).filter { !$0.isPresented }
        #expect(plans.isEmpty)

        let list = UpNextRunningListBuilder.build(from: fixture.model, context: fixture.context, now: saturday)
        let first = try #require(list.rows.first)
        #expect(first.lessonName == "Fractions 2")
        #expect(list.days.first.map { AppCalendar.shared.isDate($0.day, inSameDayAs: fixture.today) } == true)
        #expect(list.firstDayEndsBefore == nil)

        // A later refresh with no day reads from Saturday again: still nothing written.
        fixture.model.refresh(context: fixture.context)
        let after = fixture.context.safeFetch(CDFetchRequest(CDLessonAssignment.self)).filter { !$0.isPresented }
        #expect(after.isEmpty)
        #expect(fixture.model.result != nil)
    }

    @Test("Today's Up next section stays off on a Saturday")
    func dayOffTodayStaysOff() throws {
        let fixture = try seed()
        fixture.model.refresh(context: fixture.context, now: try CoreDataTestHelpers.day("2026-11-28"))
        #expect(!fixture.model.isActive)
        #expect(fixture.model.result == nil)
    }
}
