import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// schedule_presentation, reschedule_presentation and weekly_schedules warn
/// when a child would have two lessons in one half of the day (Danny,
/// 2026-12-13), and never refuse for it.
extension MCPScheduleToolsTests {

    /// A notebook with Simma Zweig and two lessons, and the Schedules lanes.
    private func twoInHalfNotebook() throws -> (tools: [MCPToolDefinition], context: NSManagedObjectContext) {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        CoreDataTestHelpers.seedLesson(
            in: context, name: "The Concept of a Multiple", area: "Math", sequence: "Multiples"
        )
        CoreDataTestHelpers.seedLesson(in: context, name: "Subtraction", area: "Math", sequence: "Operations")
        CoreDataTestHelpers.seedStudent(in: context, firstName: "Simma", lastName: "Zweig")
        TimetableService.makeStarterLanes(in: context)
        CoreDataTestHelpers.save(context)
        return (MCPNotebookTools.makeTools(context: { context }), context)
    }

    private func call(
        _ name: String, _ arguments: [String: JSONValue], in tools: [MCPToolDefinition]
    ) async throws -> String {
        try await #require(tools.first { $0.name == name }).handler(arguments)
    }

    private func plan(
        _ lesson: String, at time: String?, in tools: [MCPToolDefinition]
    ) async throws -> String {
        var arguments: [String: JSONValue] = [
            "lesson": .string(lesson), "student_names": .array([.string("Simma")]), "date": .string("2026-09-14")
        ]
        if let time { arguments["time"] = .string(time) }
        return try await call("schedule_presentation", arguments, in: tools)
    }

    @Test("A second lesson the same morning is scheduled, with a warning naming both lessons and times")
    func scheduleWarnsOnASecondMorningLesson() async throws {
        let (tools, context) = try twoInHalfNotebook()
        let first = try await plan("The Concept of a Multiple", at: "09:45", in: tools)
        #expect(!first.contains("two lessons"))

        let second = try await plan("Subtraction", at: "10:45", in: tools)
        #expect(second.contains("Scheduled"))
        #expect(second.contains(
            " Simma Z has two lessons this morning: The Concept of a Multiple at 9:45 and Subtraction at 10:45."
        ))
        #expect(context.safeFetch(CDFetchRequest(CDLessonAssignment.self)).count == 2, "a warning, not a refusal")

        let day = try await call("weekly_schedules", ["date": .string("2026-09-14")], in: tools)
        #expect(day.contains("Warnings"))
        #expect(day.contains(
            "has two lessons this morning: The Concept of a Multiple at 9:45 and Subtraction at 10:45."
        ))
    }

    @Test("reschedule_presentation warns on a move into the half, not out of it, and not on unschedule")
    func rescheduleWarnsOnlyWhenItDoublesUp() async throws {
        let (tools, context) = try twoInHalfNotebook()
        _ = try await plan("The Concept of a Multiple", at: "09:45", in: tools)
        _ = try await plan("Subtraction", at: "13:30", in: tools)
        let subtraction = try #require(
            context.safeFetch(CDFetchRequest(CDLessonAssignment.self)).first { $0.lesson?.name == "Subtraction" }
        )
        let id = try #require(subtraction.id?.uuidString)

        let morning = try await call("reschedule_presentation", [
            "presentation_id": .string(id), "time": .string("10:45")
        ], in: tools)
        #expect(morning.contains("Simma Z has two lessons this morning"))

        let afternoon = try await call("reschedule_presentation", [
            "presentation_id": .string(id), "time": .string("13:00")
        ], in: tools)
        #expect(!afternoon.contains("two lessons"))

        _ = try await call("reschedule_presentation", [
            "presentation_id": .string(id), "time": .string("11:00")
        ], in: tools)
        let off = try await call("reschedule_presentation", [
            "presentation_id": .string(id), "unschedule": .bool(true)
        ], in: tools)
        #expect(!off.contains("two lessons"))
    }
}
