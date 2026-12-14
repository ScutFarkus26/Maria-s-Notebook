import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// An in-memory notebook with Ava and Bea, its own ledger and settings store; dates count from today.
@MainActor
private struct AssistantFixture {
    let context: NSManagedObjectContext
    let ava: CDStudent
    let bea: CDStudent
    let base = UpNextLedger.inMemory()
    let store = UpNextSettingsStore.Backing.memory()

    static let moveUp: [String: JSONValue] = [
        "action": "add", "kind": "move_up", "students": ["Ava"], "subject": "math"
    ]

    static func make() throws -> AssistantFixture {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        let ava = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava", lastName: "Upper", level: .upper)
        let bea = CoreDataTestHelpers.seedStudent(in: context, firstName: "Bea", lastName: "Upper", level: .upper)
        #expect(CoreDataTestHelpers.save(context))
        return AssistantFixture(context: context, ava: ava, bea: bea)
    }

    /// A day `offset` days from today, as the tools take it.
    static func day(_ offset: Int) -> JSONValue {
        let date = Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date()
        return .string(UpNextLedger.dayString(date))
    }

    var ledger: UpNextLedger { base.withRecords(in: context) }

    func exceptions(
        _ arguments: [String: JSONValue], permission: UpNextAssistantPermission = .onlySuggest
    ) throws -> String {
        try MCPNotebookTools.upNextExceptions(arguments, in: context, base: base, permission: permission)
    }

    func settings(
        _ arguments: [String: JSONValue], permission: UpNextAssistantPermission = .proposeRules
    ) throws -> String {
        try MCPNotebookTools.upNextSettings(arguments, in: context, base: base, permission: permission, store: store)
    }

    /// A special case the teacher made herself on the page (not the assistant's).
    func teachersOwn() throws -> UpNextException {
        var exception = UpNextException(kind: .moveUp, children: [try #require(ava.id).uuidString])
        exception.addedAt = Date()
        #expect(!exception.isFromAssistant)
        ledger.saveException(exception)
        #expect(context.safeSave())
        return exception
    }

    /// Whether an add with permission is refused with a tool error.
    func refuses(_ arguments: [String: JSONValue]) -> Bool {
        refusal { _ = try exceptions(arguments, permission: .addSpecialCases) } != nil
    }

    /// The tool error's sentence, or nil when `call` doesn't throw one.
    func refusal(_ call: () throws -> Void) -> String? {
        do {
            try call()
            return nil
        } catch {
            return (error as? MCPToolError)?.message
        }
    }
}

/// What `up_next_exceptions` refuses or reuses (plan "Up next in three layers", fix round): the
/// teacher's yes, arguments refused not dropped, goals checked, nothing saved twice, list writes nothing.
@Suite("MCP up next exceptions checks")
@MainActor
struct MCPUpNextExceptionChecksTests {

    // MARK: Permission

    @Test("on refuses one that is on, and needs the teacher's yes for one that ended")
    func turnBackOn() throws {
        let fixture = try AssistantFixture.make()
        _ = try fixture.exceptions(AssistantFixture.moveUp, permission: .addSpecialCases)
        let id = try #require(fixture.ledger.exceptions.first?.id)
        let on: [String: JSONValue] = ["action": "on", "id": .string(id)]
        let alreadyOn = fixture.refusal { _ = try fixture.exceptions(on, permission: .addSpecialCases) }
        #expect(alreadyOn == "That one is already on.")
        // Its own: the assistant may end it at the standard permission.
        _ = try fixture.exceptions(["action": "end", "id": .string(id)])
        #expect(fixture.ledger.exceptions.first?.endedOn != nil)
        #expect(fixture.refusal { _ = try fixture.exceptions(on) } != nil)
        #expect(fixture.ledger.exceptions.first?.endedOn != nil)
        var confirmed = on
        confirmed["teacher_confirmed"] = true
        _ = try fixture.exceptions(confirmed)
        #expect(fixture.ledger.exceptions.first?.endedOn == nil)
    }

    @Test("Ending or removing the teacher's own needs her yes; the assistant's suggestion goes freely")
    func teachersOwnNeedsYes() throws {
        let fixture = try AssistantFixture.make()
        let own = try fixture.teachersOwn()
        let end: [String: JSONValue] = ["action": "end", "id": .string(own.id)]
        let remove: [String: JSONValue] = ["action": "remove", "id": .string(own.id)]
        #expect(fixture.refusal { _ = try fixture.exceptions(end) } != nil)
        #expect(fixture.refusal { _ = try fixture.exceptions(remove) } != nil)
        #expect(fixture.ledger.exceptions.first?.endedOn == nil)
        var confirmed = end
        confirmed["teacher_confirmed"] = true
        _ = try fixture.exceptions(confirmed)
        #expect(fixture.ledger.exceptions.first?.endedOn != nil)
        _ = try fixture.exceptions(remove, permission: .addSpecialCases)
        #expect(fixture.ledger.exceptions.isEmpty)
        var suggest = AssistantFixture.moveUp
        suggest["action"] = "suggest"
        _ = try fixture.exceptions(suggest)
        let suggestion = try #require(fixture.ledger.suggestedExceptions.first)
        _ = try fixture.exceptions(["action": "remove", "id": .string(suggestion.id)])
        #expect(fixture.ledger.suggestedExceptions.isEmpty)
    }

    // MARK: Arguments

    @Test("A kind for one child refuses two")
    func oneChild() throws {
        let fixture = try AssistantFixture.make()
        var arguments = AssistantFixture.moveUp
        arguments["students"] = ["Ava", "Bea"]
        let refusal = fixture.refusal { _ = try fixture.exceptions(arguments, permission: .addSpecialCases) }
        #expect(refusal == "Give one child for move_up.")
        #expect(fixture.ledger.exceptions.isEmpty)
    }

    @Test("per_week outside 1 to 10 is refused, never brought into range")
    func perWeekRange() throws {
        let fixture = try AssistantFixture.make()
        let base: [String: JSONValue] = [
            "action": "add", "kind": "at_most_per_week", "students": ["Ava"], "subject": "math"
        ]
        for count in [0, 11] {
            var arguments = base
            arguments["per_week"] = .int(count)
            #expect(fixture.refuses(arguments))
        }
        #expect(fixture.ledger.exceptions.isEmpty)
        var ten = base
        ten["per_week"] = 10
        _ = try fixture.exceptions(ten, permission: .addSpecialCases)
        #expect(fixture.ledger.exceptions.first?.perWeek == 10)
    }

    @Test("part is folded, and an unknown part is refused rather than read as all day")
    func partFolded() throws {
        let fixture = try AssistantFixture.make()
        let base: [String: JSONValue] = [
            "action": "add", "kind": "unavailable", "students": ["Ava"], "weekday": "Monday"
        ]
        var evening = base
        evening["part"] = "evening"
        let refusal = fixture.refusal { _ = try fixture.exceptions(evening, permission: .addSpecialCases) }
        #expect(refusal == "part is all_day, morning or afternoon.")
        var morning = base
        morning["part"] = " Morning "
        _ = try fixture.exceptions(morning, permission: .addSpecialCases)
        #expect(fixture.ledger.exceptions.first?.part == .morning)
    }

    @Test("Arguments the kind or how long can't use are refused, not dropped")
    func unusedArguments() throws {
        let fixture = try AssistantFixture.make()
        let unavailable: [String: JSONValue] = [
            "action": "add", "kind": "unavailable", "students": ["Ava"], "weekday": "Monday"
        ]
        var subject = unavailable
        subject["subject"] = "math"
        #expect(fixture.refuses(subject))
        #expect(fixture.refuses([
            "action": "add", "kind": "pause_subject", "students": ["Ava"], "subject": "math", "weekday": "Monday"
        ]))
        var fromAlone = unavailable
        fromAlone["from"] = AssistantFixture.day(3)
        #expect(fixture.refuses(fromAlone))
        #expect(fixture.refuses([
            "action": "add", "kind": "unavailable", "students": ["Ava"], "how_long": "one_day", "weekday": "Friday"
        ]))
        var workless = AssistantFixture.moveUp
        workless["work_id"] = .string(UUID().uuidString)
        #expect(fixture.refuses(workless))
        #expect(fixture.ledger.exceptions.isEmpty)
        // The same case without the extra argument is taken.
        _ = try fixture.exceptions(unavailable, permission: .addSpecialCases)
        #expect(fixture.ledger.exceptions.count == 1)
    }

    @Test("A date or until already past is refused")
    func pastDates() throws {
        let fixture = try AssistantFixture.make()
        #expect(fixture.refuses([
            "action": "add", "kind": "unavailable", "students": ["Ava"], "date": AssistantFixture.day(-3)
        ]))
        #expect(fixture.refuses([
            "action": "add", "kind": "unavailable", "students": ["Ava"], "weekday": "Monday",
            "until": AssistantFixture.day(-3)
        ]))
        #expect(fixture.ledger.exceptions.isEmpty)
        _ = try fixture.exceptions(
            ["action": "add", "kind": "unavailable", "students": ["Ava"], "date": AssistantFixture.day(2)],
            permission: .addSpecialCases
        )
        #expect(fixture.ledger.exceptions.count == 1)
    }

    // MARK: Goals

    @Test("work_finished needs a work she is on and hasn't finished, and names it")
    func workGoal() throws {
        let fixture = try AssistantFixture.make()
        let avaID = try #require(fixture.ava.id)
        let beaID = try #require(fixture.bea.id)
        let hers = CoreDataTestHelpers.seedWorkModel(in: fixture.context, title: "Bead Chains", studentID: avaID)
        let other = CoreDataTestHelpers.seedWorkModel(in: fixture.context, title: "Map", studentID: beaID)
        let done = CoreDataTestHelpers.seedWorkModel(in: fixture.context, title: "Stamps", studentID: avaID)
        done.status = .done
        #expect(CoreDataTestHelpers.save(fixture.context))
        var arguments = AssistantFixture.moveUp
        arguments["kind"] = "move_down"
        arguments["ends_when"] = "work_finished"
        arguments["work_id"] = .string(try #require(other.id).uuidString)
        #expect(fixture.refuses(arguments))
        arguments["work_id"] = .string(try #require(done.id).uuidString)
        #expect(fixture.refuses(arguments))
        #expect(fixture.ledger.exceptions.isEmpty)
        arguments["work_id"] = .string(try #require(hers.id).uuidString)
        let reply = try fixture.exceptions(arguments, permission: .addSpecialCases)
        #expect(reply.contains("Bead Chains"))
        #expect(try fixture.exceptions(["action": "list"]).contains("Bead Chains"))
    }

    @Test("lesson_given refuses a lesson she has had, and names the lesson")
    func lessonGoal() throws {
        let fixture = try AssistantFixture.make()
        let had = CoreDataTestHelpers.seedLesson(in: fixture.context, name: "Golden Beads")
        let next = CoreDataTestHelpers.seedLesson(in: fixture.context, name: "Stamp Game")
        let record = CDLessonPresentation(context: fixture.context)
        record.studentID = try #require(fixture.ava.id).uuidString
        record.lessonID = try #require(had.id).uuidString
        record.presentedAt = Calendar.current.date(byAdding: .day, value: -10, to: Date())
        #expect(CoreDataTestHelpers.save(fixture.context))
        var arguments = AssistantFixture.moveUp
        arguments["ends_when"] = "lesson_given"
        arguments["lesson_id"] = .string(try #require(had.id).uuidString)
        #expect(fixture.refuses(arguments))
        #expect(fixture.ledger.exceptions.isEmpty)
        arguments["lesson_id"] = .string(try #require(next.id).uuidString)
        let reply = try fixture.exceptions(arguments, permission: .addSpecialCases)
        #expect(reply.contains("Stamp Game"))
        #expect(try fixture.exceptions(["action": "list"]).contains("Stamp Game"))
    }

    // MARK: The same one twice

    @Test("The same suggestion twice is kept once, and a confirmed add takes it")
    func suggestionReused() throws {
        let fixture = try AssistantFixture.make()
        var suggest = AssistantFixture.moveUp
        suggest["action"] = "suggest"
        let first = try fixture.exceptions(suggest)
        let again = try fixture.exceptions(suggest)
        let suggestion = try #require(fixture.ledger.suggestedExceptions.first)
        #expect(fixture.ledger.suggestedExceptions.count == 1)
        #expect(first.contains("[id=\(suggestion.id)]"))
        #expect(again.contains("Already suggested"))
        // An add without permission doesn't make a second one either.
        _ = try fixture.exceptions(AssistantFixture.moveUp)
        #expect(fixture.ledger.suggestedExceptions.count == 1)
        var confirmed = AssistantFixture.moveUp
        confirmed["teacher_confirmed"] = true
        let added = try fixture.exceptions(confirmed)
        let exception = try #require(fixture.ledger.exceptions.first)
        #expect(added.contains("[id=\(exception.id)]"))
        #expect(fixture.ledger.suggestedExceptions.isEmpty)
        // Added again, it is already there.
        #expect(try fixture.exceptions(confirmed).contains("Already a special case"))
        #expect(fixture.ledger.exceptions.count == 1)
    }

    // MARK: Reads

    @Test("list writes nothing to the journal; an add does")
    func listWritesNothing() throws {
        let fixture = try AssistantFixture.make()
        let listed = MCPCallOutcome()
        _ = try MCPCallOutcome.$current.withValue(listed) { try fixture.exceptions(["action": "list"]) }
        #expect(listed.wroteNothing)
        let added = MCPCallOutcome()
        _ = try MCPCallOutcome.$current.withValue(added) {
            try fixture.exceptions(AssistantFixture.moveUp, permission: .addSpecialCases)
        }
        #expect(!added.wroteNothing)
    }

    @Test("An unknown action names off among the actions")
    func unknownAction() throws {
        let fixture = try AssistantFixture.make()
        let refusal = fixture.refusal { _ = try fixture.exceptions(["action": "pause"]) }
        #expect(refusal == "action is list, suggest, add, end (or off), on or remove.")
    }
}

/// What `up_next_settings` refuses or reuses: one change a proposal, kept once, group sizes
/// cross-checked, Days without a lesson while its limit is off, and read writes nothing.
@Suite("MCP up next settings checks")
@MainActor
struct MCPUpNextSettingsChecksTests {

    @Test("The same proposal twice is kept once")
    func proposalReused() throws {
        let fixture = try AssistantFixture.make()
        let arguments: [String: JSONValue] = ["action": "propose", "setting": "largest_group", "value": 4]
        _ = try fixture.settings(arguments)
        let outcome = MCPCallOutcome()
        let again = try MCPCallOutcome.$current.withValue(outcome) { try fixture.settings(arguments) }
        #expect(again.contains("Already proposed"))
        #expect(outcome.wroteNothing)
        #expect(fixture.ledger.ruleProposals.count == 1)
    }

    @Test("A proposal changes only its own setting, leaving the rest of the draft")
    func proposalAppliesOnlyItsChange() throws {
        let fixture = try AssistantFixture.make()
        _ = try fixture.settings(["action": "propose", "setting": "largest_group", "value": 4])
        let proposal = try #require(fixture.ledger.ruleProposals.first)
        var draft = UpNextSettings.standard
        draft.practiceStaleDays = 12
        draft.onePerHalf = false
        let looked = try #require(proposal.applied(to: draft))
        #expect(looked.largestGroup == 4)
        #expect(looked.practiceStaleDays == 12)
        #expect(!looked.onePerHalf)
    }

    @Test("An older whole-settings proposal still reads, but is never applied")
    func oldProposal() throws {
        let json = #"{"id":"old","words":["Largest group 5 → 4"],"settings":{"largestGroup":4}}"#
        let old = try JSONDecoder().decode(UpNextRuleProposal.self, from: Data(json.utf8))
        #expect(old.words == ["Largest group 5 → 4"])
        #expect(old.settings?.largestGroup == 4)
        #expect(old.applied(to: .standard) == nil)
    }

    @Test("Days without a lesson can be proposed while that limit is off, with words of its own")
    func childLimitDaysWhileOff() throws {
        let fixture = try AssistantFixture.make()
        var standing = UpNextSettings.standard
        standing.childLimitOn = false
        UpNextSettingsStore.saveStanding(standing, in: fixture.store)
        let reply = try fixture.settings(["action": "propose", "setting": "child_limit_days", "value": 4])
        let proposal = try #require(fixture.ledger.ruleProposals.first)
        #expect(proposal.value == 4)
        #expect(!proposal.words.isEmpty)
        #expect(reply.contains("Days without a lesson"))
        // The value it already has is still nothing to propose.
        let same = fixture.refusal {
            _ = try fixture.settings([
                "action": "propose", "setting": "child_limit_days", "value": .int(standing.childLimitDays)
            ])
        }
        #expect(same == "That is already how it is, so there is nothing to propose.")
    }

    @Test("Best size from can't pass the largest group, either way round")
    func groupSizesChecked() throws {
        let fixture = try AssistantFixture.make()
        let standing = UpNextSettingsStore.standing(in: fixture.store)
        let tooBig = fixture.refusal {
            _ = try fixture.settings([
                "action": "propose", "setting": "best_group_from", "value": .int(standing.largestGroup + 1)
            ])
        }
        #expect(tooBig != nil)
        let tooSmall = fixture.refusal {
            _ = try fixture.settings([
                "action": "propose", "setting": "largest_group", "value": .int(standing.bestGroupFrom - 1)
            ])
        }
        #expect(tooSmall != nil)
        #expect(fixture.ledger.ruleProposals.isEmpty)
    }

    @Test("read writes nothing to the journal")
    func readWritesNothing() throws {
        let fixture = try AssistantFixture.make()
        let read = MCPCallOutcome()
        _ = try MCPCallOutcome.$current.withValue(read) { try fixture.settings(["action": "read"]) }
        #expect(read.wroteNothing)
    }
}
