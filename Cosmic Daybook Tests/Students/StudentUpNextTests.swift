import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// One answer to "what is her next lesson?" (students essentials 2026-12-03,
/// item 2): the Up next line's pick, today's or the first preview day's, else
/// her earliest planned presentation not yet given.
@Suite("Student Up next answer")
@MainActor
struct StudentUpNextTests {

    // MARK: - The line's picks

    private func pick(_ lesson: String, _ children: [String], half: UpNextHalf = .morning,
                      given: Bool = false, planID: String? = nil) -> UpNextPick {
        var pick = UpNextPick(lessonID: lesson, subject: .math, children: children)
        pick.half = half
        pick.isGiven = given
        pick.planID = planID
        return pick
    }

    @Test("Today's pick first (morning before afternoon, given ones skipped), then the first preview day")
    func linePicksOrder() throws {
        let today = try CoreDataTestHelpers.day("2026-11-30")
        let tuesday = try CoreDataTestHelpers.day("2026-12-01")
        let wednesday = try CoreDataTestHelpers.day("2026-12-02")
        var todayPlan = UpNextDay(day: today)
        todayPlan.picks = [
            pick("afternoon", ["ava"], half: .afternoon),
            pick("morning", ["ava"], planID: "plan-1"),
            pick("given", ["bea"], given: true)
        ]
        var tue = UpNextDay(day: tuesday)
        tue.picks = [pick("tuesday", ["bea", "cai"])]
        var wed = UpNextDay(day: wednesday)
        wed.picks = [pick("wednesday", ["bea", "dov"])]
        let result = UpNextResult(today: todayPlan, preview: [wed, tue], grid: [:], noStrand: [:], flags: [])

        let picks = StudentUpNext.linePicks(in: result, isSchoolDay: true)
        #expect(picks["ava"] == StudentUpNext.LinePick(
            lessonID: "morning", subject: "Math", day: today, planID: "plan-1"
        ))
        #expect(picks["bea"]?.lessonID == "tuesday", "her lesson today was given: the week's next one")
        #expect(picks["cai"]?.day == tuesday)
        #expect(picks["dov"]?.lessonID == "wednesday")
        #expect(StudentUpNext.linePicks(in: result, isSchoolDay: false).isEmpty, "no school, no line")
    }

    // MARK: - From the notebook

    private struct Fixture {
        let context: NSManagedObjectContext
        let today: Date
        let fractions: [CDLesson]
        let children: [CDStudent]
        let adolescent: CDStudent
        let lines: CDLesson
    }

    /// Three upper elementary children who had Fractions 1, so the line picks
    /// Fractions 2 on Monday 2026-11-30; a child outside the line.
    private func seed() throws -> Fixture {
        let context = try CoreDataTestHelpers.makeContext()
        let fractions = (1...3).map { number in
            let lesson = CoreDataTestHelpers.seedLesson(
                in: context, name: "Fractions \(number)", area: "Math", sequence: "Fractions"
            )
            lesson.orderInSequence = Int64(number)
            return lesson
        }
        let lines = CoreDataTestHelpers.seedLesson(in: context, name: "Lines 1", area: "Geometry", sequence: "Lines")
        let children = ["Ava", "Bea", "Cai"].map {
            CoreDataTestHelpers.seedStudent(in: context, firstName: $0, lastName: "Upper", level: .upper)
        }
        // Lower elementary: outside the line (adolescents joined it 2026-12-11).
        let adolescent = CoreDataTestHelpers.seedStudent(
            in: context, firstName: "Dina", lastName: "Older", level: .lower
        )
        _ = PresentationFactory.makePresented(
            lesson: fractions[0], students: children + [adolescent],
            presentedAt: try CoreDataTestHelpers.day("2026-11-02"), context: context
        )
        #expect(CoreDataTestHelpers.save(context))
        return Fixture(
            context: context, today: try CoreDataTestHelpers.day("2026-11-30"), fractions: fractions,
            children: children, adolescent: adolescent, lines: lines
        )
    }

    @discardableResult
    private func plan(_ lesson: CDLesson, for students: [CDStudent], on day: String,
                      in context: NSManagedObjectContext) throws -> CDLessonAssignment {
        let draft = PresentationFactory.makeDraft(
            lessonID: try #require(lesson.id), studentIDs: students.compactMap(\.id), context: context
        )
        draft.schedule(onDay: try CoreDataTestHelpers.day(day))
        return draft
    }

    @Test("The line's pick wins over a later plan; outside the line, the earliest plan answers")
    func lineThenPlans() throws {
        let fixture = try seed()
        let ava = fixture.children[0]
        try plan(fixture.lines, for: [ava], on: "2026-12-10", in: fixture.context)
        try plan(fixture.lines, for: [fixture.adolescent], on: "2026-12-11", in: fixture.context)
        let soonerForDina = try plan(
            fixture.fractions[2], for: [fixture.adolescent], on: "2026-12-03", in: fixture.context
        )
        #expect(CoreDataTestHelpers.save(fixture.context))

        let ids = Set((fixture.children + [fixture.adolescent]).compactMap(\.id))
        let answers = StudentUpNext.nextLessons(
            for: ids, in: fixture.context, today: fixture.today,
            ledger: .inMemory(), settings: UpNextSettings()
        )

        let avaID = try #require(ava.id)
        let avas = try #require(answers[avaID])
        #expect(avas.lessonName == "Fractions 2")
        #expect(avas.subject == "Math")
        #expect(avas.upNextDay == fixture.today)
        #expect(avas.isUpNextPick)
        #expect(avas.scheduledFor == nil, "not on the calendar until the Mac's morning write")

        let dinaID = try #require(fixture.adolescent.id)
        let dinas = try #require(answers[dinaID])
        #expect(dinas.lessonName == "Fractions 3")
        #expect(dinas.lessonID == fixture.fractions[2].id)
        #expect(!dinas.isUpNextPick)
        #expect(dinas.scheduledFor == soonerForDina.scheduledFor)
        #expect(dinas.subject == "Math")
    }

    @Test("Without the line (the Sample Class), each child's earliest plan; a child with none has no answer")
    func plansOnly() throws {
        let fixture = try seed()
        let ava = fixture.children[0], bea = fixture.children[1]
        let given = try plan(fixture.fractions[1], for: [ava], on: "2026-11-20", in: fixture.context)
        given.markPresented(at: try CoreDataTestHelpers.day("2026-11-20"))
        try plan(fixture.lines, for: [ava, bea], on: "2026-12-04", in: fixture.context)
        try plan(fixture.fractions[2], for: [bea], on: "2026-12-01", in: fixture.context)
        #expect(CoreDataTestHelpers.save(fixture.context))

        let answers = StudentUpNext.nextLessons(
            for: Set(fixture.children.compactMap(\.id)), in: fixture.context, today: fixture.today,
            readsUpNext: false
        )
        #expect(answers[try #require(ava.id)]?.lessonName == "Lines 1", "a given lesson isn't next")
        #expect(answers[try #require(ava.id)]?.subject == "Geometry")
        #expect(answers[try #require(bea.id)]?.lessonName == "Fractions 3")
        #expect(answers[try #require(fixture.children[2].id)] == nil)

        let one = StudentUpNext.nextLesson(
            for: try #require(bea.id), in: fixture.context, today: fixture.today, readsUpNext: false
        )
        #expect(one == answers[try #require(bea.id)])
    }

    // MARK: - The cached plan

    @Test("A second call reuses the plan; a change to a lesson assignment resets it; answers match an uncached run")
    func planIsCachedPerContext() throws {
        let fixture = try seed()
        let cache = StudentUpNextCache.shared
        cache.reset()
        let ids = Set(fixture.children.compactMap(\.id))
        let settings = UpNextSettings()
        func ask() -> [UUID: StudentUpNext.NextLesson] {
            StudentUpNext.nextLessons(for: ids, in: fixture.context, today: fixture.today, settings: settings)
        }

        let base = cache.computeCount
        let first = ask()
        #expect(cache.computeCount == base + 1)
        #expect(ask() == first)
        let avaID = try #require(fixture.children[0].id)
        #expect(StudentUpNext.nextLesson(
            for: avaID, in: fixture.context, today: fixture.today, settings: settings
        ) == first[avaID])
        #expect(cache.computeCount == base + 1, "the second and third calls reused the plan")
        #expect(first[avaID]?.lessonName == "Fractions 2")

        // A plan for another day: a change to a lesson assignment.
        try plan(fixture.fractions[1], for: [fixture.children[0]], on: "2026-12-02", in: fixture.context)
        #expect(CoreDataTestHelpers.save(fixture.context))
        let second = ask()
        #expect(cache.computeCount == base + 2, "the saved plan reset the cache")
        let fresh = StudentUpNext.nextLessons(
            for: ids, in: fixture.context, today: fixture.today, ledger: .synced, settings: settings
        )
        #expect(second == fresh, "cached answers equal an uncached run")

        // Another day starts a new plan.
        _ = StudentUpNext.nextLessons(
            for: ids, in: fixture.context, today: try CoreDataTestHelpers.day("2026-12-01"), settings: settings
        )
        #expect(cache.computeCount == base + 3)
    }
}
