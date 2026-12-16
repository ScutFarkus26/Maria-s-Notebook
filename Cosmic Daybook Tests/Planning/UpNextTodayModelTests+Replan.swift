import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// "When should this start? Today" (plan "Up next rules in Settings"): the
/// rest of today is planned again. Only what Up next wrote and nobody has
/// touched comes off; Danny's own plans stay; a phone only asks the Mac.
extension UpNextTodayModelTests {

    private func openPlans(_ context: NSManagedObjectContext) -> [CDLessonAssignment] {
        context.safeFetch(CDFetchRequest(CDLessonAssignment.self)).filter { !$0.isPresented && !$0.isDeleted }
    }

    @Test("Planning today again replaces Up next's own plan and keeps Danny's")
    func replanKeepsDannys() throws {
        let fixture = try seed()
        fixture.model.refresh(context: fixture.context, now: fixture.today)
        let written = try #require(openPlans(fixture.context).first)
        let writtenID = written.id
        let mine = PresentationFactory.makeDraft(
            lesson: fixture.fractions[2], students: [fixture.children[0]], context: fixture.context
        )
        mine.schedule(onDay: fixture.today)
        #expect(CoreDataTestHelpers.save(fixture.context))

        let removed = fixture.model.replanRestOfToday(context: fixture.context, now: fixture.today)

        #expect(removed == 1)
        let open = openPlans(fixture.context)
        #expect(open.contains { $0.objectID == mine.objectID })
        #expect(!open.contains { $0.id == writtenID })
        // Planned again on the refresh that follows.
        #expect(fixture.model.ledger.written(on: fixture.today)?.isEmpty == false)
    }

    @Test("On a phone, planning today again only asks the Mac")
    func replanOnPhoneAsks() throws {
        let fixture = try seed()
        fixture.model.refresh(context: fixture.context, now: fixture.today)
        let before = openPlans(fixture.context).count
        let phone = UpNextTodayModel()
        phone.ledger = fixture.model.ledger
        phone.writesPicks = false

        #expect(phone.replanRestOfToday(context: fixture.context, now: fixture.today) == 0)
        #expect(openPlans(fixture.context).count == before)
        #expect(phone.ledger.replanRequested(on: fixture.today))
    }
}

// MARK: - After school

extension UpNextTodayModelTests {

    @Test("After clean-up, a top-up writes no lessons onto today, even from a refresh with no time")
    func noWritesAfterCleanUp() throws {
        let fixture = try seed()
        let evening = try #require(Calendar.current.date(byAdding: .hour, value: 21, to: fixture.today))
        fixture.model.clock = { evening }
        // The first look at 9 PM: nothing fits before clean-up.
        fixture.model.refresh(context: fixture.context, now: evening)
        #expect(fixture.model.ledger.written(on: fixture.today)?.isEmpty == true)
        // A strand picked or an answer given asks for a top-up; the refresh
        // that follows passes no time and used to plan from midnight.
        fixture.model.ledger.requestTopUp(on: fixture.today)
        fixture.model.refresh(context: fixture.context)
        let open = fixture.context.safeFetch(CDFetchRequest(CDLessonAssignment.self))
            .filter { !$0.isPresented && !$0.isDeleted }
        #expect(open.isEmpty)
    }
}
