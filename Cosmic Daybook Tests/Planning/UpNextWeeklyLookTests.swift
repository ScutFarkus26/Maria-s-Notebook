import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Plan "Lessons essentials", step 6: the weekly look in the Up next week
/// grid (`UpNextWeeklyLook`): school days since each child's last lesson in a
/// subject, practice older than three weeks, and "Mastered?".
@Suite("Up next weekly look")
@MainActor
struct UpNextWeeklyLookTests {

    // MARK: - Days since

    @Test("Days since counts school days back to her latest lesson in the subject")
    func daysSince() {
        var fixture = UpNextFixture(children: ["Ava", "Bea", "Cai"], pastDays: 10)
        fixture.strand("Math", "Fractions", count: 3)
        fixture.strand("Geometry", "Lines", count: 3)
        fixture.give("Ava", "Fractions-1", on: -6)
        fixture.give("Ava", "Fractions-2", on: -2)
        fixture.give("Ava", "Lines-1", on: 0)
        fixture.give("Bea", "Lines-1", on: -1)
        let input = fixture.input
        let days = input.pastSchoolDays
        func since(_ child: String, _ subject: UpNextSubject) -> Int? {
            UpNextWeeklyLook.daysSince(child: child, subject: subject, input: input, schoolDays: days)
        }

        #expect(since("Ava", .math) == 2)
        #expect(since("Ava", .geometry) == 0)
        #expect(since("Bea", .geometry) == 1)
        // Nothing in the days it looks back over: no number.
        #expect(since("Cai", .math) == nil)
    }

    @Test("Days since looks back six weeks of school days, not the line's few, and skips days off")
    func schoolDaysLookBack() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let today = AppCalendar.startOfDay(Date())
        let all = UpNextWeeklyLook.schoolDays(before: today, context: context)
        #expect(all.count > 20)
        #expect(all == all.sorted())
        #expect(all.allSatisfy { $0 < today })

        let dayOff = try #require(all.last)
        let record = CDNonSchoolDay(context: context)
        record.date = dayOff
        try context.save()
        let fewer = UpNextWeeklyLook.schoolDays(before: today, context: context)
        #expect(fewer.count == all.count - 1)
        #expect(!fewer.contains(dayOff))
    }

    // MARK: - Practice

    @Test("Practice over three weeks is listed; recent, touched or done practice is not")
    func oldPractice() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let ava = UUID()
        let lesson = UUID()
        var fixture = UpNextFixture(children: [])
        fixture.input.children = [UpNextChild(id: ava.uuidString, name: "Ava A")]
        let now = UpNextFixture.day(0)

        let old = CoreDataTestHelpers.seedWorkModel(in: context, title: "Bead frame", studentID: ava, lessonID: lesson)
        old.assignedAt = UpNextFixture.day(-28)
        let recent = CoreDataTestHelpers.seedWorkModel(in: context, title: "Recent", studentID: ava, lessonID: lesson)
        recent.assignedAt = UpNextFixture.day(-10)
        let touched = CoreDataTestHelpers.seedWorkModel(in: context, title: "Seen", studentID: ava, lessonID: lesson)
        touched.assignedAt = UpNextFixture.day(-30)
        touched.lastTouchedAt = UpNextFixture.day(-2)
        let done = CoreDataTestHelpers.seedWorkModel(in: context, title: "Done", studentID: ava, lessonID: lesson)
        done.assignedAt = UpNextFixture.day(-30)
        done.status = .done
        done.completedAt = UpNextFixture.day(-3)
        try context.save()

        let lists = UpNextWeeklyLook.practice(input: fixture.input, now: now, context: context)
        #expect(lists.old.map(\.workObjectID) == [old.objectID])
        #expect(lists.old.first?.line == "Ava A · Bead frame · 4 weeks")
        #expect(lists.masteredQuestions.isEmpty)
    }

    @Test("Still going quiets a row for a week; Done closes it")
    func answersLeaveTheList() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let coordinator = SaveCoordinator()
        coordinator.suppressAlerts = true
        let ava = UUID()
        var fixture = UpNextFixture(children: [])
        fixture.input.children = [UpNextChild(id: ava.uuidString, name: "Ava A")]
        let now = Date()
        let old = try #require(Calendar.current.date(byAdding: .day, value: -30, to: now))
        let going = CoreDataTestHelpers.seedWorkModel(in: context, title: "Going", studentID: ava)
        going.assignedAt = old
        let done = CoreDataTestHelpers.seedWorkModel(in: context, title: "Done", studentID: ava)
        done.assignedAt = old
        try context.save()
        #expect(UpNextWeeklyLook.practice(input: fixture.input, now: now, context: context).old.count == 2)

        try LessonRecorder.settle(
            [going.objectID: .stillGoing, done.objectID: .done], context: context, saveCoordinator: coordinator
        )
        #expect(UpNextWeeklyLook.practice(input: fixture.input, now: now, context: context).old.isEmpty)
        #expect(going.status.isOpen)
        #expect(!done.status.isOpen)
    }

    @Test("Practice on a lesson she has since moved past asks Mastered?, however recent")
    func masteredQuestion() throws {
        let context = try CoreDataTestHelpers.makeContext()
        let ava = UUID()
        var fixture = UpNextFixture(children: [])
        fixture.strand("Math", "Fractions", count: 3)
        fixture.input.children = [UpNextChild(id: ava.uuidString, name: "Ava A")]
        fixture.give(ava.uuidString, "Fractions-2", on: -1)

        let work = CoreDataTestHelpers.seedWorkModel(in: context, title: "", studentID: ava)
        work.lessonID = "Fractions-1"
        work.assignedAt = UpNextFixture.day(-9)
        try context.save()

        let lists = UpNextWeeklyLook.practice(input: fixture.input, now: UpNextFixture.day(0), context: context)
        #expect(lists.old.isEmpty)
        #expect(lists.masteredQuestions.map(\.workObjectID) == [work.objectID])
        #expect(lists.masteredQuestions.first?.masteredLine == "Ava A · Fractions-1 · since had Fractions-2")
    }
}
