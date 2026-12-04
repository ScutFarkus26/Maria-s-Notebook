import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// `find_lessons` prints what a lesson needs first, by name (plan "Library
/// essentials", Step 2), and `data_checks` runs the library check.
@Suite("MCP find_lessons prerequisites and library check")
@MainActor
struct MCPFindLessonsPrerequisitesTests {

    private func run(
        _ name: String, _ arguments: [String: JSONValue], in context: NSManagedObjectContext
    ) async throws -> String {
        let tools = MCPNotebookTools.makeTools(context: { context })
        let tool = try #require(tools.first { $0.name == name })
        return try await tool.handler(arguments)
    }

    private func seed(in context: NSManagedObjectContext) throws -> (rods: CDLesson, stair: CDLesson) {
        let rods = CoreDataTestHelpers.seedLesson(in: context, name: "Number Rods", area: "Math", sequence: "Numbers")
        let stair = CoreDataTestHelpers.seedLesson(in: context, name: "Bead Stair", area: "Math", sequence: "Numbers")
        let spindle = CoreDataTestHelpers.seedLesson(
            in: context, name: "Spindle Boxes", area: "Math", sequence: "Numbers"
        )
        for lesson in [rods, stair, spindle] { lesson.id = UUID() }
        rods.orderInSequence = 0
        stair.orderInSequence = 1
        spindle.orderInSequence = 2
        // Spindle Boxes needs both, and one id that matches nothing.
        spindle.prerequisiteLessonUUIDs = [try #require(rods.id), try #require(stair.id), UUID()]
        stair.prerequisiteLessonUUIDs = [try #require(rods.id)]
        #expect(CoreDataTestHelpers.save(context))
        return (rods, stair)
    }

    @Test("A search result ends with needs: the names, in the order stored; unresolved ids are skipped")
    func searchPrintsNeeds() async throws {
        let context = try CoreDataTestHelpers.makeContext()
        _ = try seed(in: context)
        let spindle = try await run("find_lessons", ["query": "spindle"], in: context)
        #expect(spindle.contains("Spindle Boxes — Math › Numbers · needs: Number Rods, Bead Stair"))
        let rods = try await run("find_lessons", ["query": "number rods"], in: context)
        #expect(!rods.contains("needs:"))
    }

    @Test("An area listing prints the same ending on each lesson that needs others")
    func listingPrintsNeeds() async throws {
        let context = try CoreDataTestHelpers.makeContext()
        _ = try seed(in: context)
        let listing = try await run("find_lessons", ["area": "Math", "sub_area": "Numbers"], in: context)
        let lines = listing.split(separator: "\n").map(String.init)
        #expect(lines.contains { $0.contains("Bead Stair") && $0.hasSuffix(" · needs: Number Rods") })
        #expect(lines.contains { $0.contains("Spindle Boxes") && $0.hasSuffix(" · needs: Number Rods, Bead Stair") })
        #expect(!lines.contains { $0.contains("] Number Rods —") && $0.contains("needs:") })
    }

    @Test("data_checks with check library lists the library's loose ends and names the check in the full run")
    func dataChecksLibrary() async throws {
        let context = try CoreDataTestHelpers.makeContext()
        let one = CoreDataTestHelpers.seedLesson(in: context, name: "Pink Tower", area: "Sensorial", sequence: "Visual")
        let two = CoreDataTestHelpers.seedLesson(in: context, name: "Pink Tower", area: "Sensorial", sequence: "Other")
        let bare = CoreDataTestHelpers.seedLesson(
            in: context, name: "Unnamed in the album", area: "Math", sequence: "X"
        )
        for lesson in [one, two, bare] { lesson.id = UUID() }
        #expect(CoreDataTestHelpers.save(context))

        let library = try await run("data_checks", ["check": "library"], in: context)
        #expect(library.contains("Same name in two strands: 1."))
        #expect(library.contains("Lessons with no real name: 1."))
        #expect(library.contains("Order differs from the album: none."))
        #expect(!library.contains("Birthdays before 1900"))

        let all = try await run("data_checks", [:], in: context)
        #expect(all.contains("Library check:"))
        #expect(all.contains("Birthdays before 1900"))
    }
}
