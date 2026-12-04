import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// `set_strand` (plan "Library essentials", Step 3): a child's current Up next
/// strand, a strand's Whole class for now switch, and a rename that keeps the
/// strand's id, each through the app's own path. The cases that touch iCloud
/// key-value storage write under names unique to this run, and clear them.
@Suite("MCP set_strand", .serialized)
@MainActor
struct MCPSetStrandToolTests {

    private struct Notebook {
        let context: NSManagedObjectContext
        let tool: MCPToolDefinition
        let ava: CDStudent
    }

    private func makeNotebook(area: String = "Math") throws -> Notebook {
        let context = try CoreDataTestHelpers.makeInMemoryStack().viewContext
        for sequence in ["Fractions", "Numeration"] {
            for number in 1...2 {
                let lesson = CoreDataTestHelpers.seedLesson(
                    in: context, name: "\(sequence) \(number)", area: area, sequence: sequence
                )
                lesson.orderInSequence = Int64(number)
                StrandService.assign(lesson)
            }
        }
        let ava = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ava", lastName: "Upper", level: .upper)
        #expect(CoreDataTestHelpers.save(context))
        let tool = try #require(MCPNotebookTools.makeTools(context: { context }).first { $0.name == "set_strand" })
        return Notebook(context: context, tool: tool, ava: ava)
    }

    private func strand(_ name: String, area: String = "Math", in context: NSManagedObjectContext) throws -> CDStrand {
        try #require(StrandService.Index(context: context).strand(area: area, name: name))
    }

    @Test("students makes it their current strand in its subject, as a record")
    func picksTheStrand() async throws {
        let notebook = try makeNotebook()
        let ava = try #require(notebook.ava.id?.uuidString)
        defer { SyncedPreferencesStore.shared.remove(key: UpNextLedger.strandsKeyPrefix + ava) }

        let output = try await notebook.tool.handler([
            "area": .string("math"), "strand": .string("numeration"), "students": .array([.string("Ava")])
        ])

        #expect(output.contains("now follows Math › Numeration in Math"))
        let numeration = try #require(try strand("Numeration", in: notebook.context).id?.uuidString)
        let picks = StrandPickStore.picks(for: ava, in: notebook.context)
        #expect(picks[.math]?.map(\.strandID) == [numeration])
        #expect(!notebook.context.hasChanges, "saved")
    }

    @Test("whole_class_for_now switches the strand and back, saying when it already was")
    func switchesWholeClass() async throws {
        let notebook = try makeNotebook()
        let fractions = try strand("Fractions", in: notebook.context)
        #expect(!fractions.wholeClassForNow)

        let switched = try await notebook.tool.handler([
            "area": .string("Math"), "strand": .string("Fractions"), "whole_class_for_now": .bool(true)
        ])
        #expect(switched.contains("is whole class for now") && !switched.contains("already"))
        #expect(fractions.wholeClassForNow)
        #expect(!notebook.context.hasChanges)

        let again = try await notebook.tool.handler([
            "area": .string("Math"), "strand": .string("Fractions"), "whole_class_for_now": .bool(true)
        ])
        #expect(again.contains("(it already was)"))
        let off = try await notebook.tool.handler([
            "area": .string("Math"), "strand": .string("Fractions"), "whole_class_for_now": .bool(false)
        ])
        #expect(off.contains("back to small groups"))
        #expect(!fractions.wholeClassForNow)
    }

    @Test("rename_to keeps the strand's id, its picks and its place, and renames the stored order")
    func renames() async throws {
        let area = "StrandToolTest-\(UUID().uuidString)"
        let orderKey = FilterOrderStore.sequenceOrderKeyPrefix + area.normalizedForComparison()
        defer {
            SyncedPreferencesStore.shared.remove(key: orderKey)
            FilterOrderStore.resetCache()
        }
        let notebook = try makeNotebook(area: area)
        let context = notebook.context
        #expect(SubAreaOrder.save(["Numeration", "", "Fractions"], area: area, in: context, using: { $0.safeSave() }))
        let numeration = try strand("Numeration", area: area, in: context)
        let id = numeration.id
        let pick = CDStrandPick(context: context)
        pick.id = UUID()
        pick.studentID = try #require(notebook.ava.id?.uuidString)
        pick.subjectRaw = UpNextSubject.math.rawValue
        pick.strandID = try #require(id?.uuidString)
        #expect(CoreDataTestHelpers.save(context))

        let output = try await notebook.tool.handler([
            "area": .string(area), "strand": .string("Numeration"), "rename_to": .string("Number Sense")
        ])

        #expect(output.contains("Renamed \(area) › Numeration to Number Sense (2 lesson(s) moved with it)"))
        #expect(numeration.id == id && numeration.name == "Number Sense")
        #expect(pick.strandID == id?.uuidString, "the pick names the strand by id")
        #expect(LessonsViewModel().groups(for: area, lessons: DataQueryService(context: context).fetchAllLessons())
            == ["Number Sense", "Fractions"])
        #expect(SyncedPreferencesStore.shared.get(key: orderKey) as? [String]
            == ["Number Sense", "Ungrouped", "Fractions"], "older builds keep its place")
        #expect(!context.hasChanges)
    }

    @Test("Nothing to change, the unfiled band, a name taken or an area Up next doesn't plan is refused")
    func refusals() async throws {
        let notebook = try makeNotebook()
        let tool = notebook.tool
        await #expect(throws: MCPToolError.self) {
            try await tool.handler(["area": .string("Math"), "strand": .string("Fractions")])
        }
        await #expect(throws: MCPToolError.self) {
            try await tool.handler([
                "area": .string("Math"), "strand": .string("Ungrouped"), "whole_class_for_now": .bool(true)
            ])
        }
        await #expect(throws: MCPToolError.self) {
            try await tool.handler([
                "area": .string("Math"), "strand": .string("Fractions"), "rename_to": .string("numeration")
            ])
        }
        let fractions = try strand("Fractions", in: notebook.context)
        #expect(fractions.name == "Fractions", "nothing renamed")

        let art = CoreDataTestHelpers.seedLesson(in: notebook.context, name: "Clay", area: "Art", sequence: "Sculpture")
        StrandService.assign(art)
        #expect(CoreDataTestHelpers.save(notebook.context))
        await #expect(throws: MCPToolError.self) {
            try await tool.handler([
                "area": .string("Art"), "strand": .string("Sculpture"), "students": .array([.string("Ava")])
            ])
        }
        #expect(!notebook.context.hasChanges, "a refusal leaves nothing half done")
    }
}
