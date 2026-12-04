import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Claude's name lookup (students essentials 2026-12-03, item 1): a child in
/// the class before one who has left, exact names before sound-alikes, by
/// `StudentNameMatcher`'s tiers. A child who has left is still reachable by
/// her id, and by her name when no child in the class answers to it.
@Suite("MCP student name lookup")
@MainActor
struct MCPStudentNameLookupTests {

    private struct Class {
        let context: NSManagedObjectContext
        let tools: [MCPToolDefinition]
        let mayaHere: CDStudent
        let mayaGone: CDStudent
        let leah: CDStudent
        let sarah: CDStudent
    }

    private func seed() throws -> Class {
        let context = try CoreDataTestHelpers.makeContext()
        let gone = try CoreDataTestHelpers.day("2026-11-20")
        let mayaHere = CoreDataTestHelpers.seedStudent(in: context, firstName: "Maya", lastName: "Tal")
        let mayaGone = CoreDataTestHelpers.seedStudent(
            in: context, firstName: "Maya", lastName: "Stern", enrollmentStatus: .withdrawn, dateWithdrawn: gone
        )
        let leah = CoreDataTestHelpers.seedStudent(
            in: context, firstName: "Leah", lastName: "Gold", enrollmentStatus: .transferred, dateWithdrawn: gone
        )
        let sarah = CoreDataTestHelpers.seedStudent(in: context, firstName: "Sarah", lastName: "Klein")
        CoreDataTestHelpers.seedStudent(in: context, firstName: "Daniela", lastName: "Ruiz")
        #expect(CoreDataTestHelpers.save(context))
        return Class(
            context: context, tools: MCPNotebookTools.makeTools(context: { context }),
            mayaHere: mayaHere, mayaGone: mayaGone, leah: leah, sarah: sarah
        )
    }

    private func message(_ body: () throws -> CDStudent) -> String? {
        do {
            _ = try body()
            return nil
        } catch let error as MCPToolError {
            return error.message
        } catch {
            return "\(error)"
        }
    }

    @Test("A first name finds the child in the class, not the one who left")
    func enrolledBeatsFormer() throws {
        let fixture = try seed()
        #expect(try MCPNotebookTools.resolveStudent(named: "Maya", in: fixture.context) == fixture.mayaHere)
        #expect(try MCPNotebookTools.resolveStudent(named: "maya", in: fixture.context) == fixture.mayaHere)
    }

    @Test("A child who left is found by her full name, her id, and her own name when no one in the class has it")
    func formerStillReachable() throws {
        let fixture = try seed()
        let context = fixture.context
        #expect(try MCPNotebookTools.resolveStudent(named: "Maya Stern", in: context) == fixture.mayaGone)
        #expect(try MCPNotebookTools.resolveStudent(named: "Maya S.", in: context) == fixture.mayaGone)
        let goneID = try #require(fixture.mayaGone.id).uuidString
        #expect(try MCPNotebookTools.resolveStudentReference(goneID, in: context) == fixture.mayaGone)
        #expect(try MCPNotebookTools.resolveStudent(named: "Leah", in: context) == fixture.leah)
    }

    @Test("record_presentation still records a lesson for a child who has left, named in full")
    func recordForFormerChild() async throws {
        let fixture = try seed()
        CoreDataTestHelpers.seedLesson(in: fixture.context, name: "Golden Beads", area: "Math", sequence: "Decimal")
        #expect(CoreDataTestHelpers.save(fixture.context))

        _ = try await #require(fixture.tools.first { $0.name == "record_presentation" }).handler([
            "lesson": .string("Golden Beads"),
            "student_names": .array([.string("Maya Stern")]),
            "date": .string("2026-11-10")
        ])
        let given = fixture.context.safeFetch(CDFetchRequest(CDLessonAssignment.self))
        #expect(given.count == 1)
        let goneID = try #require(fixture.mayaGone.id)
        #expect(given.first?.resolvedStudentIDs == [goneID])
    }

    @Test("A name that only sounds like a child's is asked about, naming her")
    func soundAlikeAsks() throws {
        let fixture = try seed()
        let reply = message { try MCPNotebookTools.resolveStudent(named: "Sara", in: fixture.context) }
        #expect(reply?.contains("Did you mean Sarah K?") == true)
        let prefix = message { try MCPNotebookTools.resolveStudent(named: "Dani", in: fixture.context) }
        #expect(prefix?.contains("Did you mean Daniela R?") == true)
    }

    @Test("The child named exactly wins over one whose name only sounds the same")
    func exactSpellingWins() throws {
        let fixture = try seed()
        let sara = CoreDataTestHelpers.seedStudent(in: fixture.context, firstName: "Sara", lastName: "Adler")
        #expect(CoreDataTestHelpers.save(fixture.context))
        #expect(try MCPNotebookTools.resolveStudent(named: "Sarah", in: fixture.context) == fixture.sarah)
        #expect(try MCPNotebookTools.resolveStudent(named: "Sara", in: fixture.context) == sara)
    }

    @Test("A lone near miss finds no one, and two children in the class still need a full name")
    func nearMissAndAmbiguity() throws {
        let fixture = try seed()
        let miss = message { try MCPNotebookTools.resolveStudent(named: "Danielle", in: fixture.context) }
        #expect(miss == "No student named \"Danielle\" was found.")

        CoreDataTestHelpers.seedStudent(in: fixture.context, firstName: "Maya", lastName: "Bloom")
        #expect(CoreDataTestHelpers.save(fixture.context))
        let both = message { try MCPNotebookTools.resolveStudent(named: "Maya", in: fixture.context) }
        #expect(both?.contains("Maya Bloom (Maya B)") == true)
        #expect(both?.contains("Maya Tal (Maya T)") == true)
        #expect(both?.contains("Stern") == false, "the child who left isn't offered")
    }
}
