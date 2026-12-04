import Foundation
import CoreData
import Testing
@testable import Daybook_Assistant

// Daybook Assistant bugs and efficiency hunt 2026-11-03, the grid's findings
// (#3, #4, #5, #6, #22, #23, #24): the ‹ › arrows and the welcome back read
// her own notebook's calendar and marks, an id-less child's tile changed id
// on every load, and an import's reload still ran after she left the tab.
@Suite("Assistant grid: class days and welcome back on two stores")
@MainActor
struct AssistantGridDaysTests {

    // MARK: - #5 The arrows and the welcome back read the classroom share only

    private func grid(_ context: NSManagedObjectContext, on day: Date) -> AssistantAttendanceViewModel {
        let model = AssistantAttendanceViewModel(
            context: context, container: nil, date: day, defaults: AssistantTestSupport.makeDefaults(),
            now: { day.addingTimeInterval(9 * 3_600) }
        )
        model.load()
        return model
    }

    @Test("The arrows don't skip a class day her own notebook has off, or stop on its school Saturday")
    func arrowsFollowTheClassCalendar() throws {
        let context = try AssistantTestSupport.splitContext()
        let shared = try AssistantTestSupport.store(CoreDataStack.sharedConfiguration, in: context)
        let mine = try AssistantTestSupport.store(CoreDataStack.privateConfiguration, in: context)
        context.assign(AssistantTestSupport.student("Ari", "Cedar", in: context), to: shared)
        // Her own notebook: Tuesday off, and Saturday a school day.
        let holiday = CDNonSchoolDay(context: context)
        holiday.date = try AssistantTestSupport.day("2031-01-07")
        context.assign(holiday, to: mine)
        let saturday = CDSchoolDayOverride(context: context)
        saturday.date = try AssistantTestSupport.day("2031-01-11")
        context.assign(saturday, to: mine)
        #expect(context.safeSave())

        let model = grid(context, on: try AssistantTestSupport.day("2031-01-06"))
        model.step(forward: true)
        #expect(model.date == (try AssistantTestSupport.day("2031-01-07")))

        let friday = grid(context, on: try AssistantTestSupport.day("2031-01-10"))
        friday.step(forward: true)
        #expect(friday.date == (try AssistantTestSupport.day("2031-01-13")))
        friday.step(forward: false)
        #expect(friday.date == (try AssistantTestSupport.day("2031-01-10")))
    }

    @Test("The class's own days off are still skipped")
    func arrowsSkipTheClassDaysOff() throws {
        let context = try AssistantTestSupport.splitContext()
        let shared = try AssistantTestSupport.store(CoreDataStack.sharedConfiguration, in: context)
        context.assign(AssistantTestSupport.student("Ari", "Cedar", in: context), to: shared)
        let holiday = CDNonSchoolDay(context: context)
        holiday.date = try AssistantTestSupport.day("2031-01-07")
        context.assign(holiday, to: shared)
        let saturday = CDSchoolDayOverride(context: context)
        saturday.date = try AssistantTestSupport.day("2031-01-11")
        context.assign(saturday, to: shared)
        #expect(context.safeSave())

        let model = grid(context, on: try AssistantTestSupport.day("2031-01-06"))
        model.step(forward: true)
        #expect(model.date == (try AssistantTestSupport.day("2031-01-08")))
        let friday = grid(context, on: try AssistantTestSupport.day("2031-01-10"))
        friday.step(forward: true)
        #expect(friday.date == (try AssistantTestSupport.day("2031-01-11")))
    }

    /// A mark in `store` for `student` on each of `isos`.
    private func mark(
        _ student: CDStudent, _ status: AttendanceStatus, on isos: [String],
        in store: NSPersistentStore, context: NSManagedObjectContext
    ) throws {
        for iso in isos {
            let record = CDAttendanceRecord(context: context)
            record.studentID = try #require(student.id?.uuidString)
            record.date = try AssistantTestSupport.day(iso)
            record.status = status
            context.assign(record, to: store)
        }
    }

    @Test("Her own notebook's marks don't make a child back after days away")
    func welcomeBackIgnoresHerOwnMarks() throws {
        let context = try AssistantTestSupport.splitContext()
        let shared = try AssistantTestSupport.store(CoreDataStack.sharedConfiguration, in: context)
        let mine = try AssistantTestSupport.store(CoreDataStack.privateConfiguration, in: context)
        let maya = AssistantTestSupport.student("Maya", "Stone", in: context)
        context.assign(maya, to: shared)
        try mark(maya, .absent, on: ["2031-01-10"], in: shared, context: context)
        try mark(maya, .absent, on: ["2031-01-08", "2031-01-09"], in: mine, context: context)
        #expect(context.safeSave())

        #expect(AttendanceWelcomeBack.returning(on: try AssistantTestSupport.day("2031-01-13"), in: context).isEmpty)
        #expect(grid(context, on: try AssistantTestSupport.day("2031-01-13")).rows.first?.daysAway == nil)
    }

    @Test("Her own notebook's days off don't make a child back after days away")
    func welcomeBackIgnoresHerOwnDaysOff() throws {
        let context = try AssistantTestSupport.splitContext()
        let shared = try AssistantTestSupport.store(CoreDataStack.sharedConfiguration, in: context)
        let mine = try AssistantTestSupport.store(CoreDataStack.privateConfiguration, in: context)
        let maya = AssistantTestSupport.student("Maya", "Stone", in: context)
        context.assign(maya, to: shared)
        // Away Tuesday, Wednesday and Friday; here Thursday, which her own notebook has off.
        try mark(maya, .absent, on: ["2031-01-07", "2031-01-08", "2031-01-10"], in: shared, context: context)
        try mark(maya, .present, on: ["2031-01-09"], in: shared, context: context)
        let holiday = CDNonSchoolDay(context: context)
        holiday.date = try AssistantTestSupport.day("2031-01-09")
        context.assign(holiday, to: mine)
        #expect(context.safeSave())

        #expect(AttendanceWelcomeBack.returning(on: try AssistantTestSupport.day("2031-01-13"), in: context).isEmpty)
    }

    @Test("The class's own marks still welcome a child back")
    func welcomeBackFromTheClass() throws {
        let context = try AssistantTestSupport.splitContext()
        let shared = try AssistantTestSupport.store(CoreDataStack.sharedConfiguration, in: context)
        let maya = AssistantTestSupport.student("Maya", "Stone", in: context)
        context.assign(maya, to: shared)
        try mark(maya, .absent, on: ["2031-01-08", "2031-01-09", "2031-01-10"], in: shared, context: context)
        #expect(context.safeSave())

        let id = try #require(maya.id?.uuidString)
        #expect(AttendanceWelcomeBack.returning(on: try AssistantTestSupport.day("2031-01-13"), in: context) == [id: 3])
    }

    // MARK: - #24 A child with no id keeps one tile

    @Test("A child with no id keeps the same row id from load to load")
    func idlessRowKeepsItsID() throws {
        let stack = try AssistantTestSupport.makeStack()
        let context = stack.viewContext
        let nameless = AssistantTestSupport.student("Ari", "Cedar", in: context)
        nameless.id = nil
        let other = AssistantTestSupport.student("Maya", "Stone", in: context)
        other.id = nil
        #expect(context.safeSave())
        let monday = try AssistantTestSupport.day("2031-01-06")

        let first = AttendanceRow(student: nameless, record: nil, shortName: "Ari", day: monday)
        let again = AttendanceRow(student: nameless, record: nil, shortName: "Ari", day: monday)
        let maya = AttendanceRow(student: other, record: nil, shortName: "Maya", day: monday)
        #expect(first.id == again.id)
        #expect(first == again)
        #expect(first.id != maya.id)
    }

}
