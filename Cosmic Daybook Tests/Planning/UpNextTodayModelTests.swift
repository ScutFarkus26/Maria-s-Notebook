import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Covers Today's Up next buttons: a child comes off a plan only when Up
/// next wrote it this morning, a plan Danny made is never changed, and the
/// year plan follows what happened, only ever later.
@Suite("Up next on Today")
@MainActor
struct UpNextTodayModelTests {

    struct Fixture {
        let context: NSManagedObjectContext
        let model: UpNextTodayModel
        let today: Date
        let fractions: [CDLesson]
        let children: [CDStudent]
    }

    func seed() throws -> Fixture {
        let context = try CoreDataTestHelpers.makeContext()
        let fractions = (1...3).map { number in
            let lesson = CoreDataTestHelpers.seedLesson(
                in: context, name: "Fractions \(number)", area: "Math", sequence: "Fractions"
            )
            lesson.orderInSequence = Int64(number)
            return lesson
        }
        let children = ["Ava", "Bea", "Cai"].map {
            CoreDataTestHelpers.seedStudent(in: context, firstName: $0, lastName: "Upper", level: .upper)
        }
        _ = PresentationFactory.makePresented(
            lesson: fractions[0], students: children,
            presentedAt: try CoreDataTestHelpers.day("2026-11-02"), context: context
        )
        #expect(CoreDataTestHelpers.save(context))
        let model = UpNextTodayModel()
        model.ledger = .inMemory()
        // The Mac, which adds picks; iPhone and iPad are covered below.
        model.writesPicks = true
        return Fixture(
            context: context, model: model, today: try CoreDataTestHelpers.day("2026-11-30"),
            fractions: fractions, children: children
        )
    }

    func id(_ student: CDStudent) -> String { student.id?.uuidString ?? "" }

    @Test("The first look on a school day writes today's lesson, once, and shows it as a card")
    func firstLookWrites() throws {
        let fixture = try seed()
        fixture.model.refresh(context: fixture.context, now: fixture.today)

        #expect(fixture.model.isActive)
        let card = try #require(fixture.model.cards.first)
        #expect(fixture.model.cards.count == 1)
        #expect(card.lessonName == "Fractions 2")
        #expect(card.planObjectID != nil)
        #expect(fixture.model.summary.hasPrefix("3 of 3 children have a lesson"))

        fixture.model.refresh(context: fixture.context, now: fixture.today)
        let plans = fixture.context.safeFetch(CDFetchRequest(CDLessonAssignment.self)).filter { !$0.isPresented }
        #expect(plans.count == 1)
    }

    @Test("Not ready the first time: the whole plan moves a day with her, and keeps a dated mark")
    func notReadyOnOwnPlan() throws {
        let fixture = try seed()
        fixture.model.refresh(context: fixture.context, now: fixture.today)
        let card = try #require(fixture.model.cards.first)
        let plan = try #require(fixture.model.plan(for: card, in: fixture.context))
        let ava = id(fixture.children[0])

        try fixture.model.takeOff([ava], from: card, notReady: true, context: fixture.context)

        #expect(plan.studentIDs.contains(ava))
        #expect(plan.studentIDs.count == 3)
        let day = try #require(plan.scheduledFor)
        #expect(AppCalendar.shared.startOfDay(for: day) > fixture.today)
        #expect(fixture.model.ledger.notReady(for: ava)[card.pick.lessonID]?.count == 1)
        #expect(fixture.model.message?.contains("The group waits a day with her") == true)
    }

    @Test("Not today on a plan Danny made keeps his plan exactly as it was")
    func dannysPlanStays() throws {
        let fixture = try seed()
        let mine = PresentationFactory.makeDraft(
            lesson: fixture.fractions[1], students: fixture.children, context: fixture.context
        )
        mine.schedule(onDay: fixture.today)
        #expect(CoreDataTestHelpers.save(fixture.context))

        fixture.model.refresh(context: fixture.context, now: fixture.today)
        let card = try #require(fixture.model.cards.first)
        #expect(card.pick.isTarget)
        let ava = id(fixture.children[0])
        try fixture.model.takeOff([ava], from: card, notReady: false, context: fixture.context)

        #expect(mine.studentIDs.contains(ava))
        #expect(mine.state == .scheduled)
        #expect(fixture.model.message?.contains("Your plan stays on the calendar") == true)
        #expect(fixture.model.ledger.notToday(on: fixture.today).contains(ava))
    }

    @Test("Given records the lesson for the others; a Not ready child comes off and leaves no plan behind")
    func givenWithOneNotReady() throws {
        let fixture = try seed()
        // The fixture's day at 10 AM: the refresh after Given reads the clock,
        // and the real one (a later day, or past clean-up) planned Ava again.
        let ten = try #require(AppCalendar.shared.date(byAdding: .hour, value: 10, to: fixture.today))
        fixture.model.clock = { ten }
        fixture.model.refresh(context: fixture.context, now: fixture.today)
        let card = try #require(fixture.model.cards.first)
        let plan = try #require(fixture.model.plan(for: card, in: fixture.context))
        let ava = id(fixture.children[0])
        let given = fixture.model.given(for: plan, name: { $0.uuidString }, context: fixture.context)
        try fixture.model.record(
            given, UpNextRecording(outcomes: [ava.uppercased(): .notReady]), now: ten,
            context: fixture.context, saveCoordinator: SaveCoordinator()
        )

        #expect(plan.isPresented)
        #expect(!plan.studentIDs.contains(ava))
        #expect(plan.studentIDs.count == 2)
        // Ready for next may add the next lesson to the Inbox; no plan of this lesson is left for Ava.
        let open = fixture.context.safeFetch(CDFetchRequest(CDLessonAssignment.self)).filter { !$0.isPresented }
        #expect(!open.contains { $0.lessonID == card.pick.lessonID && $0.studentIDs.contains(ava) })
        #expect(fixture.model.ledger.notReady(for: ava)[card.pick.lessonID]?.count == 1)
    }

    @Test("The year plan follows: later targets move later by their spacing, never earlier")
    func yearPlanFollows() throws {
        let fixture = try seed()
        let ava = id(fixture.children[0])
        func entry(_ lesson: CDLesson, order: Int64, on iso: String) throws -> CDYearPlanEntry {
            let entry = CDYearPlanEntry(context: fixture.context)
            entry.studentID = ava
            entry.lessonID = lesson.id?.uuidString ?? ""
            entry.sequenceGroupKey = "math|fractions"
            entry.orderInSequence = order
            entry.spacingSchoolDays = 2
            entry.plannedDate = try CoreDataTestHelpers.day(iso)
            return entry
        }
        _ = try entry(fixture.fractions[1], order: 2, on: "2026-11-20")
        let third = try entry(fixture.fractions[2], order: 3, on: "2026-11-24")
        let farOff = try CoreDataTestHelpers.day("2027-01-11")
        let later = CDYearPlanEntry(context: fixture.context)
        later.studentID = ava
        later.lessonID = UUID().uuidString
        later.sequenceGroupKey = "math|fractions"
        later.orderInSequence = 4
        later.plannedDate = farOff

        let moved = UpNextYearPlanFollow.follow(
            childID: ava, lessonID: fixture.fractions[1].id?.uuidString ?? "",
            on: fixture.today, notReady: false, in: fixture.context
        )

        #expect(moved == 1)
        let thirdDay = try #require(third.plannedDate)
        #expect(thirdDay > fixture.today)
        #expect(later.plannedDate == farOff)
    }

    @Test("On iPhone and iPad nothing is added: the line waits for the Mac, then shows its picks")
    func iPhoneWaitsForTheMac() throws {
        let fixture = try seed()
        let phone = UpNextTodayModel()
        phone.ledger = fixture.model.ledger
        phone.writesPicks = false
        func openPlans() -> Int {
            fixture.context.safeFetch(CDFetchRequest(CDLessonAssignment.self)).filter { !$0.isPresented }.count
        }

        phone.refresh(context: fixture.context, now: fixture.today)
        #expect(phone.isActive)
        #expect(phone.cards.isEmpty)
        #expect(phone.waitingOnMac == UpNextTodayModel.waitingOnMacLine)
        #expect(openPlans() == 0)

        // A top-up asked for on the phone is still the Mac's to do.
        phone.ledger.requestTopUp(on: fixture.today)
        phone.refresh(context: fixture.context, now: fixture.today)
        #expect(openPlans() == 0)

        // The Mac writes; the phone shows the Mac's card.
        fixture.model.refresh(context: fixture.context, now: fixture.today)
        #expect(openPlans() == 1)
        phone.refresh(context: fixture.context, now: fixture.today)
        #expect(phone.waitingOnMac == nil)
        #expect(phone.cards.map(\.lessonName) == ["Fractions 2"])
        #expect(phone.cards.first?.planObjectID != nil)
    }
}
