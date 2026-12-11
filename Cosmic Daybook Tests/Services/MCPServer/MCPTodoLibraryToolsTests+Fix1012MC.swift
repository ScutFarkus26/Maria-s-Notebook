import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

// Bug hunt 2026-10-12, agent MC: a dated Someday todo that never reaches
// Today (#23), a tag filter that never matched (#24), archived book clubs,
// retired jobs and children who left (#29), and no-op replies journaled as
// writes (#20).

@Suite("MCP todos, library and jobs (Fix1012MC)")
@MainActor
struct MCPTodoLibraryToolsFix1012MCTests {
    private func makeTools() throws -> (tools: [MCPToolDefinition], context: NSManagedObjectContext) {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        return (MCPNotebookTools.makeTools(context: { context }), context)
    }

    private func call(
        _ name: String, _ arguments: [String: JSONValue], in tools: [MCPToolDefinition]
    ) async throws -> String {
        let tool = try #require(tools.first { $0.name == name })
        return try await tool.handler(arguments)
    }

    /// The refusal's message, or a marker that the call didn't refuse.
    private func refusal(
        _ name: String, _ arguments: [String: JSONValue], in tools: [MCPToolDefinition]
    ) async -> String {
        do {
            _ = try await call(name, arguments, in: tools)
            return "no refusal"
        } catch let error as MCPToolError {
            return error.message
        } catch {
            return "unexpected: \(error)"
        }
    }

    private func day(_ iso: String) -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: iso)!
    }

    private func seedTodo(_ title: String, in context: NSManagedObjectContext) -> CDTodoItem {
        let todo = CDTodoItem(context: context)
        todo.title = title
        return todo
    }

    // MARK: - #23: a date takes a todo out of Someday, and Someday clears the date

    @Test("update_todo with a scheduled date takes a Someday todo out of Someday")
    func scheduledDateLeavesSomeday() async throws {
        let (tools, context) = try makeTools()
        let todo = seedTodo("Order more bead bars", in: context)
        todo.isSomeday = true
        #expect(CoreDataTestHelpers.save(context))

        let reply = try await call("update_todo", [
            "todo_id": .string(try #require(todo.id).uuidString),
            "scheduled_date": .string("2026-10-14")
        ], in: tools)

        #expect(todo.isSomeday == false)
        #expect(todo.scheduledDate.map { AppCalendar.isSameDay($0, day("2026-10-14")) } == true)
        #expect(reply.contains("out of someday"))
    }

    @Test("update_todo moving a todo to Someday clears its scheduled day but keeps the deadline")
    func somedayClearsScheduledDay() async throws {
        let (tools, context) = try makeTools()
        let todo = seedTodo("Call the frame shop", in: context)
        todo.scheduledDate = day("2026-10-14")
        todo.dueDate = day("2026-10-30")
        #expect(CoreDataTestHelpers.save(context))

        _ = try await call("update_todo", [
            "todo_id": .string(try #require(todo.id).uuidString),
            "is_someday": .bool(true)
        ], in: tools)

        #expect(todo.isSomeday)
        #expect(todo.scheduledDate == nil)
        #expect(todo.dueDate.map { AppCalendar.isSameDay($0, day("2026-10-30")) } == true)
    }

    @Test("update_todo refuses a scheduled date and Someday together, changing nothing")
    func scheduledDateAndSomedayRefused() async throws {
        let (tools, context) = try makeTools()
        let todo = seedTodo("Sort the art cupboard", in: context)
        #expect(CoreDataTestHelpers.save(context))

        let message = await refusal("update_todo", [
            "todo_id": .string(try #require(todo.id).uuidString),
            "scheduled_date": .string("2026-10-14"),
            "is_someday": .bool(true)
        ], in: tools)

        #expect(message.contains("someday"))
        #expect(todo.scheduledDate == nil)
        #expect(todo.isSomeday == false)
    }

    // MARK: - #29: archived book clubs, retired jobs, children who left
}
