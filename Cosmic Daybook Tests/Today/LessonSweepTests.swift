import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Plan "Lessons essentials", steps 2, 4 and 5: the Given sheet's answers,
/// the end-of-day sweep (never closes a plan by itself), its link, and Next up.
@Suite("Lesson sweep, Next up and the Given sheet's answers")
@MainActor
struct LessonSweepTests {
    private struct Fixture {
        let context: NSManagedObjectContext
        let coordinator: SaveCoordinator
        let lesson: CDLesson
        let ava: CDStudent
        let ben: CDStudent
        let today: Date
        let yesterday: Date
    }

    private func makeFixture() throws -> Fixture {
        let context = try CoreDataTestHelpers.makeContext()
        let coordinator = SaveCoordinator()
        coordinator.suppressAlerts = true
        let lesson = CoreDataTestHelpers.seedLesson(in: context, name: "Lines", area: "Geometry", sequence: "Lines")
        let ava = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava")
        let ben = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ben")
        let today = AppCalendar.startOfDay(Date())
        let yesterday = try #require(AppCalendar.shared.date(byAdding: .day, value: -1, to: today))
        try context.save()
        return Fixture(
            context: context, coordinator: coordinator, lesson: lesson, ava: ava, ben: ben,
            today: today, yesterday: yesterday
        )
    }

    private func plan(_ fixture: Fixture, on day: Date?, _ students: [CDStudent]) -> CDLessonAssignment {
        let plan = PresentationFactory.makeDraft(lesson: fixture.lesson, students: students, context: fixture.context)
        if let day { plan.schedule(onDay: day) }
        return plan
    }

    // MARK: - The sweep

    @Test("The sweep lists every unanswered plan, today's and earlier, by day, latest first")
    func sweepGroupsByDay() throws {
        let fixture = try makeFixture()
        _ = plan(fixture, on: fixture.today, [fixture.ava])
        _ = plan(fixture, on: fixture.yesterday, [fixture.ben])
        let given = plan(fixture, on: fixture.yesterday, [fixture.ava])
        given.markPresented(at: fixture.yesterday)
        _ = plan(fixture, on: nil, [fixture.ben])
        try fixture.context.save()

        let days = LessonSweep.days(today: fixture.today, name: { _ in "A" }, context: fixture.context)
        #expect(days.map(\.day) == [fixture.today, fixture.yesterday])
        #expect(LessonSweep.count(days) == 2)
        let count = TodaySweepCount.read(today: fixture.today, context: fixture.context)
        #expect(count == TodaySweepCount(earlier: 1, today: 1))
        let morning = try #require(AppCalendar.shared.date(byAdding: .hour, value: 9, to: fixture.today))
        let afternoon = try #require(AppCalendar.shared.date(byAdding: .hour, value: 16, to: fixture.today))
        #expect(count.shown(at: morning) == 1)
        #expect(count.shown(at: afternoon) == 2)
        #expect(LessonSweep.title(count: 2) == "Before you go: 2 lessons not answered")
    }

    @Test("Before 3 PM, Before you go lists earlier days only: today's lessons haven't happened yet")
    func morningSweepLeavesOutToday() throws {
        let fixture = try makeFixture()
        _ = plan(fixture, on: fixture.today, [fixture.ava])
        _ = plan(fixture, on: fixture.today, [fixture.ben])
        let earlier = plan(fixture, on: fixture.yesterday, [fixture.ben])
        try fixture.context.save()

        let calendar = AppCalendar.shared
        let morning = try #require(calendar.date(bySettingHour: 8, minute: 29, second: 0, of: fixture.today))
        let lunch = try #require(calendar.date(bySettingHour: 14, minute: 59, second: 0, of: fixture.today))
        let afternoon = try #require(calendar.date(bySettingHour: 15, minute: 0, second: 0, of: fixture.today))
        #expect(!TodaySweepCount.countsToday(at: morning))
        #expect(!TodaySweepCount.countsToday(at: lunch))
        #expect(TodaySweepCount.countsToday(at: afternoon))

        let before = LessonSweep.days(
            today: morning, includesToday: false, name: { _ in "A" }, context: fixture.context
        )
        #expect(before.map(\.day) == [fixture.yesterday])
        #expect(before.flatMap(\.rows).map(\.objectID) == [earlier.objectID])

        let after = LessonSweep.days(
            today: afternoon, includesToday: true, name: { _ in "A" }, context: fixture.context
        )
        #expect(after.map(\.day) == [fixture.today, fixture.yesterday])
        #expect(LessonSweep.count(after) == 3)
    }

    @Test("Before 3 PM a morning with only today's lessons has nothing to answer")
    func morningSweepWithOnlyTodayIsEmpty() throws {
        let fixture = try makeFixture()
        _ = plan(fixture, on: fixture.today, [fixture.ava])
        try fixture.context.save()
        #expect(LessonSweep.days(
            today: fixture.today, includesToday: false, name: { _ in "A" }, context: fixture.context
        ).isEmpty)
        let morning = try #require(AppCalendar.shared.date(bySettingHour: 8, minute: 29, second: 0, of: fixture.today))
        #expect(TodaySweepCount.read(today: fixture.today, context: fixture.context).shown(at: morning) == 0)
        #expect(TodayWrapUp.automatic(now: morning, isSchoolDay: true, showsToday: true) == .teaching)
    }

    @Test("A plan already answered Not given in Up next's old question stays out of the sweep")
    func oldNotGivenStaysOut() throws {
        let fixture = try makeFixture()
        let answered = plan(fixture, on: fixture.yesterday, [fixture.ava])
        let open = plan(fixture, on: fixture.yesterday, [fixture.ben])
        try fixture.context.save()
        let notGiven: Set<String> = [try #require(answered.id).uuidString]

        let left = LessonSweep.unanswered(today: fixture.today, notGiven: notGiven, context: fixture.context)
        #expect(left.map(\.objectID) == [open.objectID])
        #expect(!answered.isDeleted && answered.scheduledFor != nil)
    }

    @Test("Given, all had it records it on the plan's own day")
    func sweepGivenOnItsDay() throws {
        let fixture = try makeFixture()
        let old = plan(fixture, on: fixture.yesterday, [fixture.ava, fixture.ben])
        try fixture.context.save()
        let row = try #require(LessonSweep.days(today: fixture.today, name: { _ in "A" }, context: fixture.context)
            .first?.rows.first)

        let receipt = try LessonSweep.givenAllHadIt(row, context: fixture.context, saveCoordinator: fixture.coordinator)
        #expect(receipt.recorded.count == 2)
        #expect(old.isPresented)
        #expect(old.presentedAt.map { AppCalendar.shared.isDate($0, inSameDayAs: fixture.yesterday) } == true)
        #expect(LessonSweep.days(today: fixture.today, name: { _ in "A" }, context: fixture.context).isEmpty)
    }

    @Test("Back to Next up only takes the date off: nothing is recorded, closed or deleted")
    func backToNextUpKeepsThePlan() throws {
        let fixture = try makeFixture()
        let old = plan(fixture, on: fixture.yesterday, [fixture.ava])
        try fixture.context.save()
        let row = try #require(LessonSweep.days(today: fixture.today, name: { _ in "A" }, context: fixture.context)
            .first?.rows.first)

        try LessonSweep.backToNextUp(row, context: fixture.context, saveCoordinator: fixture.coordinator)
        #expect(!old.isDeleted)
        #expect(!old.isPresented)
        #expect(old.scheduledFor == nil)
        #expect(old.resolvedStudentIDs == [try #require(fixture.ava.id)])
        #expect(NextUpList.rows(subject: { _ in nil }, context: fixture.context).map(\.objectID) == [old.objectID])
    }

    // MARK: - Next up

    @Test("Next up lists undated plans longest wait first, and Add to Today dates one today")
    func nextUpOrderAndAdd() throws {
        let fixture = try makeFixture()
        let recent = plan(fixture, on: nil, [fixture.ava])
        recent.createdAt = fixture.today
        let older = plan(fixture, on: nil, [fixture.ben])
        older.createdAt = AppCalendar.shared.date(byAdding: .day, value: -6, to: fixture.today)
        try fixture.context.save()

        let rows = NextUpList.rows(now: fixture.today, subject: { _ in "Math" }, context: fixture.context)
        #expect(rows.map(\.objectID) == [older.objectID, recent.objectID])
        #expect(rows.first?.detail == "Math · 1 child · waited 6 days")

        let first = try #require(rows.first)
        try NextUpList.addToToday(
            first, day: fixture.today, context: fixture.context, saveCoordinator: fixture.coordinator
        )
        #expect(older.scheduledFor.map { AppCalendar.shared.isDate($0, inSameDayAs: fixture.today) } == true)
        #expect(throws: NextUpList.AddError.gone) {
            try NextUpList.addToToday(first, context: fixture.context, saveCoordinator: fixture.coordinator)
        }
    }

    // MARK: - The link

    @Test("cosmicdaybook://sweep names the sweep; anything after it names nothing")
    func sweepLink() throws {
        #expect(NotebookLink.target(from: try #require(URL(string: "cosmicdaybook://sweep"))) == .sweep)
        #expect(NotebookLink.target(from: try #require(URL(string: "cosmicdaybook://sweep/"))) == .sweep)
        #expect(NotebookLink.target(from: try #require(URL(string: "cosmicdaybook://sweep/today"))) == nil)
        #expect(NotebookLink.target(from: try #require(URL(string: "cosmicdaybook://sweep?x=1"))) == nil)
        let requests = WindowCreateRequests()
        requests.ask(.endOfDaySweep)
        #expect(requests.consumeStudentRequest() == nil)
        #expect(requests.consumeSweep())
        #expect(!requests.consumeSweep())
    }

    // MARK: - The Given sheet's answers

    @Test("The sheet starts at Had it, Absent from attendance, Practising off; the big-group line counts")
    func givenAnswersDefaults() {
        let children = (0..<10).map { index in
            UpNextRecordChild(id: "C\(index)", name: "Child \(index)", checkFirst: nil, isAbsent: index == 9)
        }
        var answers = GivenAnswers(children)
        #expect(answers.outcome(of: children[0]) == .hadIt)
        #expect(answers.outcome(of: children[9]) == .absent)
        #expect(answers.bigGroupLine(children) == "Everyone took part · 9 here, 1 away")
        #expect(!answers.everyonePractising(children))

        answers.outcomes["C1"] = .notReady
        answers.practising.insert("C2")
        answers.mastered.insert("C3")
        #expect(answers.bigGroupLine(children) == "8 took part · 9 here, 1 away, 1 not ready · 1 practice")
        let recording = answers.recording(children, on: nil)
        #expect(recording.outcomes["C0"] == .hadIt)
        #expect(recording.outcomes["C1"] == .notReady)
        #expect(recording.outcomes["C2"] == .practising)
        #expect(recording.outcomes["C9"] == .absent)
        #expect(recording.mastered == ["C3"])

        answers.setEveryone(.notReady, children)
        #expect(answers.outcome(of: children[9]) == .absent)
        #expect(!answers.anyoneHadIt(children))
    }

    @Test("Switching the Day chip swaps in that day's Absent and leaves other answers alone")
    func givenAnswersSwitchDay() {
        var away = UpNextRecordChild(id: "A", name: "Away today", checkFirst: nil, isAbsent: true)
        away.isAbsentOnOtherDay = false
        var awayThen = UpNextRecordChild(id: "B", name: "Away then", checkFirst: nil, isAbsent: false)
        awayThen.isAbsentOnOtherDay = true
        let here = UpNextRecordChild(id: "C", name: "Here both", checkFirst: nil, isAbsent: false)
        let children = [away, awayThen, here]
        var answers = GivenAnswers(children)
        answers.practising.insert("B")
        answers.outcomes["C"] = .notReady

        answers.switchDay(toOther: true, children)
        #expect(answers.outcome(of: away) == .hadIt)
        #expect(answers.outcome(of: awayThen) == .absent)
        #expect(!answers.practising.contains("B"))
        #expect(answers.outcome(of: here) == .notReady)

        answers.switchDay(toOther: false, children)
        #expect(answers.outcome(of: away) == .absent)
        #expect(answers.outcome(of: awayThen) == .hadIt)
        #expect(answers.outcome(of: here) == .notReady)
    }
}
