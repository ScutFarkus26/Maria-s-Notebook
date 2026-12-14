import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Up next with the Merged classes add-on (plan "Merged classes add-on"):
/// off, the other class isn't on Up next at all; on, they are planned only
/// in the teacher's times with them, the lessons already planned for them
/// first, in small groups of about the add-on's size, never mixed with an
/// upper child outside that time.
@Suite("Up next: merged classes")
@MainActor
struct UpNextMergedClassesTests {

    private static func day(_ number: Int) throws -> Date {
        try #require(AppCalendar.shared.date(from: DateComponents(year: 2026, month: 12, day: number)))
    }

    private struct Notebook {
        let context: NSManagedObjectContext
        let ava: CDStudent
        let sara: CDStudent
    }

    /// Ava (upper) and Sara (adolescent), with the starter lanes.
    private func notebook() throws -> Notebook {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        TimetableService.makeStarterLanes(in: context)
        let ava = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava", lastName: "U", level: .upper)
        let sara = CoreDataTestHelpers.seedStudent(in: context, firstName: "Sara", lastName: "Z", level: .adolescent)
        #expect(CoreDataTestHelpers.save(context))
        return Notebook(context: context, ava: ava, sara: sara)
    }

    /// A Practical Life lesson (outside Up next's six subjects) planned for
    /// `students` on `day`.
    @discardableResult
    private func planOutsideTheLine(_ students: [CDStudent], on day: Date, in context: NSManagedObjectContext)
        -> CDLessonAssignment {
        let lesson = CoreDataTestHelpers.seedLesson(
            in: context, name: "Folding Cloths", area: "Practical Life", sequence: "Care of the Environment"
        )
        let plan = PresentationFactory.makeDraft(lesson: lesson, students: students, context: context)
        plan.schedule(onDay: day)
        #expect(CoreDataTestHelpers.save(context))
        return plan
    }

    private static var tuesdays: MergedClassesSettings {
        var settings = MergedClassesSettings()
        settings.times = [
            MergedClassesSettings.Time(weekday: "Tuesday", start: 615, length: 45),
            MergedClassesSettings.Time(weekday: "Thursday", start: 615, length: 45)
        ]
        return settings
    }

    // MARK: - Off

    @Test("Off: no adolescent is loaded onto Up next")
    func offLoadsNoAdolescents() throws {
        let notebook = try notebook()
        let loaded = UpNextLoader(context: notebook.context, ledger: .inMemory())
            .load(today: try Self.day(15), settings: .standard, mergedClasses: .off)
        #expect(loaded.input.children.map(\.id) == [try #require(notebook.ava.id?.uuidString)])
        #expect(loaded.input.otherClass == nil)
    }

    @Test("Off: a lesson planned for an adolescent is neither counted nor placed")
    func offIgnoresAdolescentPlans() throws {
        let notebook = try notebook()
        let tuesday = try Self.day(15)
        planOutsideTheLine([notebook.sara], on: tuesday, in: notebook.context)
        let loaded = UpNextLoader(context: notebook.context, ledger: .inMemory())
            .load(today: tuesday, settings: .standard, mergedClasses: .off)
        #expect(loaded.input.otherClassPlans.isEmpty)
        #expect(loaded.input.otherLessons[tuesday] == nil)
    }

    @Test("Off: a fresh notebook's timing days have no window for the other class")
    func offTimingDaysHaveNoOtherClassWindow() throws {
        let notebook = try notebook()
        // Unset in memory: a notebook with adolescents but no time set up stays off.
        let ledger = UpNextLedger.inMemory()
        let days = UpNextTimingDays.days(from: try Self.day(15), count: 2, ledger: ledger, in: notebook.context)
        #expect(days.allSatisfy { $0.lessonWindows.isEmpty && !$0.otherClassOnlyInWindows })
        let loaded = UpNextLoader(context: notebook.context, ledger: ledger)
            .load(today: try Self.day(15), settings: .standard)
        #expect(!loaded.input.children.contains { $0.isAdolescent })
    }

    // MARK: - On

    @Test("On: adolescents are picked only on the days of the teacher's time with them")
    func onPicksAdolescentsOnlyOnTheirDays() {
        let result = UpNextEngine.plan(UpNextAdolescentTests.fixture(timeDays: [0, 2]).input)
        let adolescents: Set<String> = ["Sarah Z", "Sarah M", "Tiffy", "Baila"]
        let days = [result.today] + result.preview
        for (offset, day) in days.enumerated() where ![0, 2].contains(offset) {
            #expect(!day.picks.contains { $0.children.contains(where: adolescents.contains) }, "day \(offset)")
        }
        #expect(result.today.picks.contains { $0.children.contains(where: adolescents.contains) })
    }

    @Test("On: seven due for one lesson make two groups, four and three")
    func groupsOfAboutThree() {
        let names = (1...7).map { "Teen \($0)" }
        var fixture = UpNextFixture(children: names)
        fixture.input.children = fixture.input.children.map {
            UpNextChild(id: $0.id, name: $0.name, isAdolescent: true)
        }
        fixture.input.otherClass = UpNextOtherClass(
            subjects: [.math], groupSize: 3, capacity: [UpNextFixture.day(0): 3],
            half: [UpNextFixture.day(0): .morning], joinsSometimes: []
        )
        fixture.strand("Math", "Fractions", count: 4)
        for name in names {
            fixture.current(name, .math, "Fractions")
            fixture.give(name, "Fractions-1", on: -10)
        }
        let result = UpNextEngine.plan(fixture.input)
        let groups = result.today.picks.filter { $0.lessonID == "Fractions-2" }.map(\.children.count).sorted()
        #expect(groups == [3, 4])
        #expect(Set(result.today.picks.flatMap(\.children)) == Set(names))
    }

    @Test("On: a lesson already planned for them, in any subject, is placed first in their time")
    func plannedLessonOutsideLibraryIsPlacedFirst() throws {
        let notebook = try notebook()
        let tuesday = try Self.day(15)
        let plan = planOutsideTheLine([notebook.sara], on: tuesday, in: notebook.context)
        let ledger = UpNextLedger.inMemory()
        MergedClassesAddOn.save(Self.tuesdays, in: ledger.addOnStore)
        MergedClassesAddOn.setEnabled(true, in: ledger.addOnStore)

        let loader = UpNextLoader(context: notebook.context, ledger: ledger)
        let loaded = loader.load(today: tuesday, settings: .standard)
        let planID = try #require(plan.id?.uuidString)
        let theirs = try #require(loaded.input.otherClassPlans.first { $0.id == planID })
        #expect(theirs.children == [try #require(notebook.sara.id?.uuidString)])
        #expect(loaded.input.otherClassLessonNames[theirs.lessonID] == "Folding Cloths")

        let result = UpNextEngine.plan(loaded.input)
        let now = try #require(AppCalendar.shared.date(bySettingHour: 8, minute: 0, second: 0, of: tuesday))
        let list = UpNextRunningListBuilder.build(
            reading: (result, loaded), ledger: ledger, context: notebook.context, now: now,
            calendar: AppCalendar.shared
        )
        let row = try #require(list.rows.first { $0.planID?.uppercased() == planID.uppercased() })
        #expect(row.timed.dayIndex == 0)
        #expect(row.timed.start >= 615 && row.timed.end <= 660)
    }

    @Test("On: the Dec 15 case: no lesson mixes the levels, and none of theirs is at 8:45")
    func dec15MultipleNeverAt845() {
        // Baila, Chaviva and Hadassah (adolescents) and Dalia (upper) are
        // all due for The Concept of a Multiple.
        let teens = ["Baila", "Chaviva", "Hadassah"]
        var fixture = UpNextFixture(children: ["Dalia"] + teens)
        fixture.input.children = fixture.input.children.map {
            UpNextChild(id: $0.id, name: $0.name, isAdolescent: teens.contains($0.id))
        }
        fixture.input.otherClass = UpNextOtherClass(
            subjects: [.math, .geometry], groupSize: 3,
            capacity: [UpNextFixture.day(0): 3, UpNextFixture.day(2): 3],
            half: [UpNextFixture.day(0): .morning, UpNextFixture.day(2): .morning], joinsSometimes: []
        )
        fixture.strand("Math", "Multiples", count: 4)
        for child in ["Dalia"] + teens {
            fixture.current(child, .math, "Multiples")
            fixture.give(child, "Multiples-1", on: -10)
        }
        let result = UpNextEngine.plan(fixture.input)
        let picks = result.today.picks
        #expect(!picks.contains { $0.children.contains("Dalia") && $0.children.contains(where: teens.contains) })
        #expect(picks.contains { $0.lessonID == "Multiples-2" && Set($0.children) == Set(teens) })
        #expect(picks.contains { $0.lessonID == "Multiples-2" && $0.children == ["Dalia"] })

        // Timed on a Tuesday with the time 10:15–11:00.
        var day = UpNextTimingDay(day: UpNextFixture.day(0), start: 8 * 60 + 45, cleanUp: 15 * 60 + 15)
        day.lessonWindows = [UpNextBusy(start: 615, end: 660, title: "With the adolescents", children: Set(teens.map {
            $0.uppercased()
        }))]
        day.otherClassChildren = Set(teens.map { $0.uppercased() })
        day.otherClassOnlyInWindows = true
        let items = picks.enumerated().map { index, pick in
            UpNextTimingItem(id: "\(index)", children: Set(pick.children.map { $0.uppercased() }), length: 30)
        }
        let timing = UpNextTiming.schedule(items, days: [day], nowMinute: nil)
        for (index, pick) in picks.enumerated() where pick.children.contains(where: teens.contains) {
            let timed = timing.item("\(index)")
            #expect(timed?.dayIndex == 0)
            #expect((timed?.start ?? 0) >= 615 && (timed?.end ?? .max) <= 660)
        }
    }

    @Test("Timing: a later day's group never takes this day's time, and a child has one lesson in it")
    func laterDayGroupWaitsForItsDay() {
        let tuesday = UpNextFixture.day(0)
        let thursday = UpNextFixture.day(2)
        let teens = Set(["T1", "T2", "T3", "T4", "T5", "T6"])
        func window(_ date: Date) -> UpNextTimingDay {
            var day = UpNextTimingDay(day: date, start: 8 * 60 + 45, cleanUp: 15 * 60 + 15)
            day.lessonWindows = [UpNextBusy(start: 615, end: 660, title: "With the adolescents", children: teens)]
            day.otherClassChildren = teens
            day.otherClassOnlyInWindows = true
            return day
        }
        let items = [
            UpNextTimingItem(id: "tue-a", children: ["T1", "T2", "T3"], length: 30, plannedDay: tuesday),
            UpNextTimingItem(id: "tue-b", children: ["T4", "T5", "T6"], length: 30, plannedDay: tuesday),
            UpNextTimingItem(id: "thu-a", children: ["T1", "T2", "T3"], length: 30, plannedDay: thursday)
        ]
        let timing = UpNextTiming.schedule(items, days: [window(tuesday), window(thursday)], nowMinute: nil)
        // Tuesday's two groups share the time: 22 minutes each, rounded to 20.
        #expect(timing.item("tue-a")?.dayIndex == 0)
        #expect(timing.item("tue-b")?.dayIndex == 0)
        #expect(timing.item("tue-a")?.end == 635)
        #expect(timing.item("tue-b")?.start == 635)
        // Thursday's group waits for Thursday.
        #expect(timing.item("thu-a")?.dayIndex == 1)
        #expect(timing.item("thu-a")?.start == 615)
    }

    @Test("Loader: their plan on a day with no time with them isn't timed or counted")
    func planOnDayWithoutTimeIsLeftAlone() throws {
        let book = try notebook()
        let wednesday = try Self.day(16)
        planOutsideTheLine([book.sara], on: wednesday, in: book.context)
        let loaded = UpNextLoader(context: book.context, ledger: .inMemory())
            .load(today: try Self.day(14), mergedClasses: MergedClassesResolved(isOn: true, settings: Self.tuesdays))
        #expect(loaded.input.otherClassPlans.isEmpty)
        #expect(loaded.input.otherClass?.capacity[wednesday] == nil)
    }
}
