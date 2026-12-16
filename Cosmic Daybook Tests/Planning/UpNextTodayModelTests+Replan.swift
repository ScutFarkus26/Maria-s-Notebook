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

// MARK: - Planning today again late in the day (bug hunt 2026-12-15)

extension UpNextTodayModelTests {

    @Test("Planning today again at 1 PM keeps the morning's lessons, which may be given and not yet answered")
    func replanAfterMorningKeepsMorning() throws {
        let fixture = try seed()
        fixture.model.refresh(context: fixture.context, now: fixture.today)
        let written = try #require(openPlans(fixture.context).first)
        written.scheduledFor = DayHalfPlanner.slot(0, in: .morning, on: fixture.today, using: AppCalendar.shared)
        #expect(CoreDataTestHelpers.save(fixture.context))
        let onePM = try #require(AppCalendar.shared.date(byAdding: .hour, value: 13, to: fixture.today))

        let removed = fixture.model.replanRestOfToday(context: fixture.context, now: onePM)

        #expect(removed == 0)
        #expect(openPlans(fixture.context).contains { $0.objectID == written.objectID })
    }

    @Test("Planning today again after clean-up changes nothing")
    func replanAfterCleanUpChangesNothing() throws {
        let fixture = try seed()
        fixture.model.refresh(context: fixture.context, now: fixture.today)
        let before = Set(openPlans(fixture.context).map(\.objectID))
        let writtenBefore = fixture.model.ledger.written(on: fixture.today)
        let evening = try #require(AppCalendar.shared.date(byAdding: .hour, value: 20, to: fixture.today))

        #expect(fixture.model.replanRestOfToday(context: fixture.context, now: evening) == 0)
        #expect(Set(openPlans(fixture.context).map(\.objectID)) == before)
        #expect(fixture.model.ledger.written(on: fixture.today) == writtenBefore)
    }

    @Test("Only lessons still to come count as ahead")
    func stillAheadRules() throws {
        let calendar = AppCalendar.shared
        let day = calendar.startOfDay(for: Date())
        let morning = DayHalfPlanner.slot(2, in: .morning, on: day, using: calendar)
        let afternoon = DayHalfPlanner.slot(2, in: .afternoon, on: day, using: calendar)
        let atTwo = DayHalfPlanner.settingTime(hour: 14, minute: 0, on: day, using: calendar)
        let cleanUp = 15 * 60 + 15
        #expect(UpNextTodayModel.stillAhead(morning, nowMinute: 10 * 60, cleanUp: cleanUp, calendar: calendar))
        #expect(!UpNextTodayModel.stillAhead(morning, nowMinute: 13 * 60, cleanUp: cleanUp, calendar: calendar))
        #expect(UpNextTodayModel.stillAhead(afternoon, nowMinute: 13 * 60, cleanUp: cleanUp, calendar: calendar))
        #expect(UpNextTodayModel.stillAhead(atTwo, nowMinute: 13 * 60, cleanUp: cleanUp, calendar: calendar))
        #expect(!UpNextTodayModel.stillAhead(atTwo, nowMinute: 14 * 60 + 5, cleanUp: cleanUp, calendar: calendar))
        #expect(!UpNextTodayModel.stillAhead(afternoon, nowMinute: 16 * 60, cleanUp: cleanUp, calendar: calendar))
    }
}

// MARK: - Not given, then a top-up the same day (bug hunt 2026-12-15)

extension UpNextTodayModelTests {

    @Test("A lesson answered Not given today doesn't come back onto today with a later top-up")
    func notGivenStaysOffToday() throws {
        let fixture = try seed()
        let calendar = AppCalendar.shared
        let ten = try #require(calendar.date(byAdding: .hour, value: 10, to: fixture.today))
        fixture.model.refresh(context: fixture.context, now: fixture.today)
        let plan = try #require(openPlans(fixture.context).first { $0.scheduledFor != nil })
        let row = LessonSweep.Row(
            objectID: plan.objectID, lessonName: "Fractions 2", day: fixture.today,
            childNames: "Ava, Bea, Cai", absentNames: []
        )
        let coordinator = SaveCoordinator()
        coordinator.suppressAlerts = true
        try LessonSweep.backToNextUp(
            row, context: fixture.context, saveCoordinator: coordinator, ledger: fixture.model.ledger, now: ten
        )
        #expect(fixture.model.ledger.withRecords(in: fixture.context).sentBack(on: fixture.today).count == 3)

        // A strand picked later asks for a top-up.
        fixture.model.ledger.requestTopUp(on: fixture.today)
        fixture.model.refresh(context: fixture.context, now: ten.addingTimeInterval(300))

        let onToday = openPlans(fixture.context).filter {
            $0.scheduledFor.map { calendar.isDate($0, inSameDayAs: fixture.today) } == true
        }
        #expect(onToday.isEmpty)
        #expect(plan.scheduledFor == nil, "it waits in Up next with no day")
    }
}
