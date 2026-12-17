import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// `update_meeting_entry` and the `MeetingEdit` it shares with the app's
/// Edit Meeting form.
@Suite("MCP Meeting Edits")
@MainActor
struct MCPMeetingEditToolTests {
    private struct Fixture {
        let tools: [MCPToolDefinition]
        let context: NSManagedObjectContext
        let meeting: CDStudentMeeting
        let meetingID: String

        func update(_ arguments: [String: JSONValue]) async throws -> String {
            let tool = try #require(tools.first { $0.name == "update_meeting_entry" })
            var all = arguments
            if all["meeting_id"] == nil { all["meeting_id"] = .string(meetingID) }
            return try await tool.handler(all)
        }
    }

    /// Ora's meeting on 2026-08-27, filed the way create_meeting_entry files one.
    private func makeFixture() async throws -> Fixture {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        let tools = MCPNotebookTools.makeTools(context: { context })
        CoreDataTestHelpers.seedStudent(in: context, firstName: "Ora", lastName: "Levi")
        CoreDataTestHelpers.save(context)
        let create = try #require(tools.first { $0.name == "create_meeting_entry" })
        _ = try await create.handler([
            "student": .string("Ora"),
            "date": .string("2026-08-27"),
            "reflection": .string("Racks and tubes going well."),
            "lesson_requests": .string("Division on paper."),
            "guide_notes": .string("Tired after lunch.")
        ])
        let meeting = try #require(context.safeFetch(CDFetchRequest(CDStudentMeeting.self)).first)
        let id = try #require(meeting.id?.uuidString)
        return Fixture(tools: tools, context: context, meeting: meeting, meetingID: id)
    }

    @Test("Given fields replace, the rest stay, and the reply names what changed")
    func editsGivenFields() async throws {
        let fixture = try await makeFixture()
        let reply = try await fixture.update([
            "date": .string("2026-08-26"),
            "reflection": .string("  Racks and tubes finished.  "),
            "focus": .string("Long division"),
            "completed": .bool(false)
        ])
        let meeting = fixture.meeting
        #expect(MCPNotebookTools.dayString(meeting.date) == "2026-08-26")
        #expect(meeting.reflection == "Racks and tubes finished.")
        #expect(meeting.focus == "Long division")
        #expect(!meeting.completed)
        #expect(meeting.requests == "Division on paper.")
        #expect(meeting.guideNotes == "Tired after lunch.")
        #expect(reply.contains("Ora Levi"))
        #expect(reply.contains("date, completed, reflection, focus"))
        #expect(!reply.contains("guide notes"))
        #expect(!fixture.context.hasChanges, "the edit is saved")
    }

    @Test("An empty string clears a field")
    func emptyStringClears() async throws {
        let fixture = try await makeFixture()
        let reply = try await fixture.update(["guide_notes": .string(""), "lesson_requests": .string("")])
        #expect(fixture.meeting.guideNotes.isEmpty)
        #expect(fixture.meeting.requests.isEmpty)
        #expect(fixture.meeting.reflection == "Racks and tubes going well.")
        #expect(reply.contains("lesson requests, guide notes"))
    }

    @Test("A day still to come is refused and nothing changes")
    func refusesFutureDay() async throws {
        let fixture = try await makeFixture()
        let tomorrow = try #require(AppCalendar.shared.date(byAdding: .day, value: 1, to: Date()))
        await #expect(throws: MCPToolError.self) {
            _ = try await fixture.update([
                "date": .string(MCPNotebookTools.dayString(tomorrow)),
                "reflection": .string("Should not land.")
            ])
        }
        #expect(MCPNotebookTools.dayString(fixture.meeting.date) == "2026-08-27")
        #expect(fixture.meeting.reflection == "Racks and tubes going well.")
    }

    @Test("An unknown or malformed id is refused")
    func refusesUnknownID() async throws {
        let fixture = try await makeFixture()
        await #expect(throws: MCPToolError.self) {
            _ = try await fixture.update(["meeting_id": .string(UUID().uuidString), "focus": .string("x")])
        }
        await #expect(throws: MCPToolError.self) {
            _ = try await fixture.update(["meeting_id": .string("not-an-id"), "focus": .string("x")])
        }
        #expect(fixture.meeting.focus != "x")
    }

    @Test("A call with nothing to change is refused")
    func refusesNothingGiven() async throws {
        let fixture = try await makeFixture()
        await #expect(throws: MCPToolError.self) {
            _ = try await fixture.update([:])
        }
    }

    @Test("Values the meeting already has change nothing and say so")
    func sameValuesChangeNothing() async throws {
        let fixture = try await makeFixture()
        let reply = try await fixture.update([
            "date": .string("2026-08-27"), "reflection": .string("Racks and tubes going well.")
        ])
        #expect(reply.hasPrefix("Nothing to change"))
        #expect(!fixture.context.hasChanges)
    }

    // MARK: - MeetingEdit (the app's Edit Meeting form writes through it)

    @Test("MeetingEdit keeps the time of day when the day is unchanged")
    func sameDayKeepsTime() async throws {
        let fixture = try await makeFixture()
        let meeting = fixture.meeting
        let day = try #require(meeting.date)
        let heldAt = try #require(AppCalendar.shared.date(bySettingHour: 10, minute: 15, second: 0, of: day))
        meeting.date = heldAt
        var edit = MeetingEdit(meeting)
        edit.date = AppCalendar.startOfDay(heldAt)
        edit.requests = "Fractions"
        #expect(edit.apply(to: meeting) == [.requests])
        #expect(meeting.date == heldAt)
    }

    @Test("MeetingEdit with nothing changed reports no fields")
    func unchangedEditReportsNothing() async throws {
        let fixture = try await makeFixture()
        #expect(MeetingEdit(fixture.meeting).apply(to: fixture.meeting).isEmpty)
        #expect(MeetingEdit.isHeld(Date()))
        let tomorrow = try #require(AppCalendar.shared.date(byAdding: .day, value: 1, to: Date()))
        #expect(!MeetingEdit.isHeld(tomorrow))
    }
}
