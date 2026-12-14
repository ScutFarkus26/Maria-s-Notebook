import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Time is Up next's only limit (Danny, 2026-12-11: "remove the limit. time
/// should be the only limit."): the engine picks every due child, the
/// morning write adds only the picks that fit before clean-up, and the day
/// check says in time words when today's calendar runs past it.
@Suite("Up next time limit", .serialized)
@MainActor
struct UpNextTimeLimitTests {

    struct Fixture {
        let context: NSManagedObjectContext
        let model: UpNextTodayModel
        let today: Date
        let children: [CDStudent]
        let lessons: [CDLesson]
    }

    /// Four children, each in her own Math strand, so each gets her own
    /// 30-minute lesson; a short day from 8:45 to 9:30 fits two (a lesson
    /// may start up to clean-up).
    func seed() throws -> Fixture {
        let context = try CoreDataTestHelpers.makeContext()
        let names = ["Ava", "Bea", "Cai", "Dov"]
        var lessons: [CDLesson] = []
        for offset in names.indices {
            for number in 1...3 {
                let lesson = CoreDataTestHelpers.seedLesson(
                    in: context, name: "S\(offset) \(number)", area: "Math", sequence: "S\(offset)"
                )
                lesson.orderInSequence = Int64(number)
                lessons.append(lesson)
            }
        }
        let children = names.map {
            CoreDataTestHelpers.seedStudent(in: context, firstName: $0, lastName: "Upper", level: .upper)
        }
        // Meetings off, so no due child's held meeting takes the short day
        // (plan "Meetings at times" books those first).
        for child in children { child.meetingRhythmDays = NSNumber(value: 0) }
        // Each child's latest lesson sets her strand.
        for (offset, child) in children.enumerated() {
            _ = PresentationFactory.makePresented(
                lesson: lessons[offset * 3], students: [child],
                presentedAt: try CoreDataTestHelpers.day("2026-11-02"), context: context
            )
        }
        #expect(CoreDataTestHelpers.save(context))
        let today = try CoreDataTestHelpers.day("2026-11-30")
        let model = UpNextTodayModel()
        model.ledger = .inMemory()
        model.writesPicks = true
        model.ledger.setDayTimes(.init(start: 8 * 60 + 45, cleanUp: 9 * 60 + 30), on: today, today: today)
        return Fixture(context: context, model: model, today: today, children: children, lessons: lessons)
    }

    func plansToday(_ fixture: Fixture) -> [CDLessonAssignment] {
        fixture.context.safeFetch(CDFetchRequest(CDLessonAssignment.self)).filter {
            !$0.isPresented && $0.scheduledFor.map { AppCalendar.shared.isDate($0, inSameDayAs: fixture.today) } == true
        }
    }

    @Test("Every due child is picked, but the morning write adds only what fits before clean-up")
    func writesOnlyWhatFits() throws {
        let fixture = try seed()
        let loaded = UpNextLoader(context: fixture.context, ledger: fixture.model.ledger).load(today: fixture.today)
        #expect(UpNextEngine.plan(loaded.input).today.picks.count == 4, "no count limit in the engine")

        fixture.model.refresh(context: fixture.context, now: fixture.today)

        #expect(plansToday(fixture).count == 2)
        #expect(fixture.model.notFittingToday == 0)
    }

    @Test("Lessons on today's calendar past clean-up give one line in time words")
    func dayCheckInTime() throws {
        let fixture = try seed()
        fixture.model.refresh(context: fixture.context, now: fixture.today)
        // Danny adds two more of his own for today.
        for offset in 2...3 {
            let plan = PresentationFactory.makeDraft(
                lesson: fixture.lessons[offset * 3 + 2], students: [fixture.children[offset]], context: fixture.context
            )
            plan.schedule(onDay: fixture.today)
        }
        #expect(CoreDataTestHelpers.save(fixture.context))

        fixture.model.refresh(context: fixture.context, now: fixture.today)
        fixture.model.updateDayCheck(
            lessons: plansToday(fixture), lessonName: { _ in "A lesson" }, name: { _ in "A child" }
        )

        #expect(fixture.model.notFittingToday == 2)
        #expect(fixture.model.dayCheckLines.first == "2 of today's lessons don't fit before clean-up.")
    }
}
