import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// `up_next_exceptions` and `up_next_settings` for the assistant (plan "Up
/// next in three layers", step 7): what an add does at each permission, the
/// new kinds and ends, and proposals that never change the settings. Every
/// test uses its own in-memory ledger, permission and settings store.
@Suite("MCP up next assistant tools")
@MainActor
struct MCPUpNextAssistantToolsTests {

    private struct Fixture {
        let context: NSManagedObjectContext
        let base = UpNextLedger.inMemory()
        let store = UpNextSettingsStore.Backing.memory()

        var ledger: UpNextLedger { base.withRecords(in: context) }

        func exceptions(
            _ arguments: [String: JSONValue], permission: UpNextAssistantPermission = .onlySuggest
        ) throws -> String {
            try MCPNotebookTools.upNextExceptions(arguments, in: context, base: base, permission: permission)
        }

        func settings(
            _ arguments: [String: JSONValue], permission: UpNextAssistantPermission = .onlySuggest
        ) throws -> String {
            try MCPNotebookTools.upNextSettings(
                arguments, in: context, base: base, permission: permission, store: store
            )
        }
    }

    private func makeFixture() throws -> Fixture {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        _ = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava", lastName: "Upper", level: .upper)
        _ = CoreDataTestHelpers.seedStudent(in: context, firstName: "Bea", lastName: "Upper", level: .upper)
        #expect(CoreDataTestHelpers.save(context))
        return Fixture(context: context)
    }

    private let moveUp: [String: JSONValue] = [
        "action": "add", "kind": "move_up", "students": ["Ava"], "subject": "math"
    ]

    @Test("The registry lists up_next_settings with write annotations")
    func registered() throws {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        let tools = MCPNotebookTools.makeTools(context: { context })
        let tool = try #require(tools.first { $0.name == "up_next_settings" })
        #expect(tool.title == "Up Next Settings")
        #expect(!tool.annotations.readOnlyHint)
        #expect(tools.count == 70)
    }

    @Test("Add without permission becomes a suggestion and says so")
    func addWithoutPermission() throws {
        let fixture = try makeFixture()
        let reply = try fixture.exceptions(moveUp)
        #expect(reply.contains("suggestion"))
        #expect(fixture.ledger.exceptions.isEmpty)
        #expect(fixture.ledger.suggestedExceptions.count == 1)
        #expect(fixture.ledger.suggestedExceptions.first?.addedAt == nil)
    }

    @Test("Add with teacher_confirmed saves a real special case")
    func addConfirmed() throws {
        let fixture = try makeFixture()
        var arguments = moveUp
        arguments["teacher_confirmed"] = true
        _ = try fixture.exceptions(arguments)
        let saved = try #require(fixture.ledger.exceptions.first)
        #expect(saved.kind == .moveUp && saved.fromNote && saved.addedAt != nil)
        #expect(fixture.ledger.suggestedExceptions.isEmpty)
    }

    @Test("Add with permission saves a real special case")
    func addWithPermission() throws {
        let fixture = try makeFixture()
        _ = try fixture.exceptions(moveUp, permission: .addSpecialCases)
        #expect(fixture.ledger.exceptions.count == 1)
        #expect(fixture.ledger.suggestedExceptions.isEmpty)
    }

    @Test("Suggest waits for the teacher and never enters the special cases")
    func suggest() throws {
        let fixture = try makeFixture()
        var arguments = moveUp
        arguments["action"] = "suggest"
        let reply = try fixture.exceptions(arguments, permission: .proposeRules)
        #expect(reply.contains("Add it"))
        #expect(fixture.ledger.exceptions.isEmpty)
        #expect(fixture.ledger.suggestedExceptions.count == 1)
    }

    @Test("The new kinds parse, with several weekdays and a weekly limit")
    func newKinds() throws {
        let fixture = try makeFixture()
        _ = try fixture.exceptions([
            "action": "add", "kind": "only_in", "students": ["Ava", "Bea"], "subject": "math",
            "weekdays": ["Monday", "Wednesday"]
        ], permission: .addSpecialCases)
        _ = try fixture.exceptions([
            "action": "add", "kind": "at_most_per_week", "students": ["Ava"], "subject": "language", "per_week": 2
        ], permission: .addSpecialCases)
        _ = try fixture.exceptions([
            "action": "add", "kind": "not_on", "students": ["Bea"], "weekdays": ["Friday"]
        ], permission: .addSpecialCases)
        let saved = fixture.ledger.exceptions
        #expect(saved.first { $0.kind == .onlyIn }?.days == [2, 4])
        #expect(saved.first { $0.kind == .onlyIn }?.children.count == 2)
        #expect(saved.first { $0.kind == .atMostPerWeek }?.perWeek == 2)
        #expect(saved.first { $0.kind == .notOn }?.days == [6])
        #expect(throws: MCPToolError.self) {
            _ = try fixture.exceptions([
                "action": "add", "kind": "at_most_per_week", "students": ["Ava"], "subject": "math"
            ], permission: .addSpecialCases)
        }
    }

    @Test("ends_when lesson_given needs a lesson, and must fit the kind")
    func endsWhen() throws {
        let fixture = try makeFixture()
        var arguments = moveUp
        arguments["ends_when"] = "lesson_given"
        #expect(throws: MCPToolError.self) { _ = try fixture.exceptions(arguments, permission: .addSpecialCases) }
        let lesson = CoreDataTestHelpers.seedLesson(in: fixture.context, name: "Golden Beads")
        #expect(CoreDataTestHelpers.save(fixture.context))
        arguments["lesson_id"] = .string(try #require(lesson.id?.uuidString))
        _ = try fixture.exceptions(arguments, permission: .addSpecialCases)
        let saved = try #require(fixture.ledger.exceptions.first)
        #expect(saved.endsWhen == .lessonGiven && saved.lessonID == lesson.id?.uuidString)
        arguments["ends_when"] = "back_in_school"
        #expect(throws: MCPToolError.self) { _ = try fixture.exceptions(arguments, permission: .addSpecialCases) }
    }

    @Test("List shows the author, the state and the id, and the suggestions")
    func list() throws {
        let fixture = try makeFixture()
        _ = try fixture.exceptions(moveUp, permission: .addSpecialCases)
        var suggestion = moveUp
        suggestion["action"] = "suggest"
        suggestion["students"] = ["Bea"]
        _ = try fixture.exceptions(suggestion)
        let id = try #require(fixture.ledger.exceptions.first?.id)
        let text = try fixture.exceptions(["action": "list"])
        #expect(text.contains("added by your assistant; on"))
        #expect(text.contains("[id=\(id)]"))
        #expect(text.contains("Suggestions waiting"))
        _ = try fixture.exceptions(["action": "end", "id": .string(id)])
        #expect(try fixture.exceptions([:]).contains("ended"))
        _ = try fixture.exceptions(["action": "remove", "id": .string(id)])
        #expect(fixture.ledger.exceptions.isEmpty)
    }

    @Test("Propose is refused below proposeRules")
    func proposeRefused() throws {
        let fixture = try makeFixture()
        let arguments: [String: JSONValue] = ["action": "propose", "setting": "largest_group", "value": 4]
        #expect(throws: MCPToolError.self) { _ = try fixture.settings(arguments, permission: .addSpecialCases) }
        #expect(fixture.ledger.ruleProposals.isEmpty)
    }

    @Test("Propose saves a proposal and never changes the settings")
    func proposeSaved() throws {
        let fixture = try makeFixture()
        let before = UpNextSettingsStore.standing(in: fixture.store)
        let reply = try fixture.settings([
            "action": "propose", "setting": "largest_group", "value": 4, "why": "Smaller groups"
        ], permission: .proposeRules)
        #expect(reply.contains("waits"))
        let proposal = try #require(fixture.ledger.ruleProposals.first)
        // Only the change is kept, never a whole set of settings.
        #expect(proposal.setting == "largest_group" && proposal.value == 4 && proposal.settings == nil)
        #expect(proposal.why == "Smaller groups")
        #expect(reply.contains("[id=\(proposal.id)]"))
        let applied = try #require(proposal.applied(to: before))
        #expect(applied.largestGroup == 4)
        #expect(proposal.words == applied.changes(from: before))
        #expect(UpNextSettingsStore.standing(in: fixture.store) == before)
        // A value that changes nothing is refused.
        #expect(throws: MCPToolError.self) {
            _ = try fixture.settings([
                "action": "propose", "setting": "largest_group", "value": .int(before.largestGroup)
            ], permission: .proposeRules)
        }
    }

    @Test("An idea asked again is counted")
    func ideas() throws {
        let fixture = try makeFixture()
        _ = try fixture.settings(["action": "idea", "text": "No Math on Fridays for Ava"])
        let again = try fixture.settings(["action": "idea", "text": "no math on fridays for ava"])
        #expect(again.contains("2 times"))
        #expect(fixture.ledger.ideas.count == 1)
        #expect(fixture.ledger.ideas.first?.count == 2)
    }

    @Test("Read says the basics and the assistant's permission")
    func read() throws {
        let fixture = try makeFixture()
        let text = try fixture.settings([:], permission: .addSpecialCases)
        #expect(text.contains("Largest group: 5"))
        #expect(text.contains("Add special cases"))
    }
}
