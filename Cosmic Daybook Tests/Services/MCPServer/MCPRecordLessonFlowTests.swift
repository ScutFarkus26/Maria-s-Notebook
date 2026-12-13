import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Claude's `record_presentation` with the "How did it go?" sheet's newer
/// answers (plan "Giving a lesson", step 10): understanding, needed_first,
/// not_ready_reason and follow_up_together, written as the sheet writes them.
@Suite("MCP record_presentation: the lesson flow's answers")
@MainActor
struct MCPRecordLessonFlowTests {

    @Test("Shaky, needed first, together and why not ready are written")
    func flowFields() async throws {
        let stack = try CoreDataTestHelpers.makeInMemoryStack()
        let context = stack.viewContext
        let tools = MCPNotebookTools.makeTools(context: { context })
        let lesson = CoreDataTestHelpers.seedLesson(
            in: context, name: "Checkerboard", area: "Math", sequence: "Multiplication"
        )
        let ora = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ora", lastName: "Levi")
        let etty = CoreDataTestHelpers.seedStudent(in: context, firstName: "Etty", lastName: "Klein")
        let dov = CoreDataTestHelpers.seedStudent(in: context, firstName: "Dov", lastName: "Stern")
        CoreDataTestHelpers.save(context)
        let ids = try [ora, etty, dov].map { try #require($0.id) }

        let tool = try #require(tools.first { $0.name == "record_presentation" })
        _ = try await tool.handler([
            "lesson": .string("Checkerboard"),
            "student_names": .array([.string("Ora"), .string("Etty"), .string("Dov")]),
            "follow_up_together": .bool(true),
            "student_observations": .array([
                .object(["student": .string("Ora"), "follow_up": .string("follow_up"),
                         "understanding": .string("shaky"), "needed_first": .bool(true)]),
                .object(["student": .string("Etty"), "follow_up": .string("follow_up")]),
                .object(["student": .string("Dov"), "follow_up": .string("not_ready"),
                         "not_ready_reason": .string("more_practice")])
            ])
        ])

        let made = context.safeFetch(CDFetchRequest(CDWorkModel.self)).filter { !$0.isDeleted }
        let oraWork = try #require(made.first { $0.studentID == ids[0].uuidString })
        let ettyWork = try #require(made.first { $0.studentID == ids[1].uuidString })
        #expect(oraWork.isNeededFirst)
        #expect(!ettyWork.isNeededFirst)
        #expect(oraWork.assignmentID != nil && oraWork.assignmentID == ettyWork.assignmentID)
        let dovWork = try #require(made.first { $0.studentID == ids[2].uuidString })
        #expect(dovWork.kind == .practiceLesson)
        #expect(dovWork.isNeededFirst)

        let lessonID = try #require(lesson.id).uuidString.uppercased()
        let ledger = UpNextLedger.synced.withRecords(in: context)
        #expect(ledger.shaky(for: ids[0].uuidString)[lessonID] != nil)
        #expect(ledger.notReadyWhy(for: ids[2].uuidString)[lessonID]?.reason == .morePractice)
    }

    @Test("An unknown understanding is refused in plain words")
    func refusesUnknownUnderstanding() async throws {
        let stack = try CoreDataTestHelpers.makeInMemoryStack()
        let context = stack.viewContext
        let tools = MCPNotebookTools.makeTools(context: { context })
        _ = CoreDataTestHelpers.seedLesson(in: context, name: "Checkerboard", area: "Math", sequence: "Multiplication")
        _ = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ora", lastName: "Levi")
        CoreDataTestHelpers.save(context)
        let tool = try #require(tools.first { $0.name == "record_presentation" })
        await #expect(throws: MCPToolError.self) {
            _ = try await tool.handler([
                "lesson": .string("Checkerboard"),
                "student_names": .array([.string("Ora")]),
                "student_observations": .array([
                    .object(["student": .string("Ora"), "understanding": .string("so-so")])
                ])
            ])
        }
    }

    @Test("A refused batch takes its Present again back out of key-value storage")
    func refusedBatchTakesBackPresentAgain() async throws {
        let stack = try CoreDataTestHelpers.makeInMemoryStack()
        let context = stack.viewContext
        let tools = MCPNotebookTools.makeTools(context: { context })
        _ = CoreDataTestHelpers.seedLesson(in: context, name: "Checkerboard", area: "Math", sequence: "Multiplication")
        _ = CoreDataTestHelpers.seedLesson(in: context, name: "Bead Frame", area: "Math", sequence: "Place Value")
        _ = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ora", lastName: "Levi")
        let dov = CoreDataTestHelpers.seedStudent(in: context, firstName: "Dov", lastName: "Stern")
        _ = CoreDataTestHelpers.seedStudent(in: context, firstName: "Etty", lastName: "Klein")
        CoreDataTestHelpers.save(context)
        let dovID = try #require(dov.id).uuidString
        let tool = try #require(tools.first { $0.name == "record_presentation" })
        // Etty already had the Bead Frame, so filing it again with no purpose is refused.
        _ = try await tool.handler([
            "lesson": .string("Bead Frame"), "student_names": .array([.string("Etty")]),
            "date": .string("2026-12-01")
        ])

        await #expect(throws: MCPToolError.self) {
            _ = try await tool.handler(["presentations": .array([
                .object([
                    "lesson": .string("Checkerboard"),
                    "student_names": .array([.string("Ora"), .string("Dov")]),
                    "student_observations": .array([
                        .object(["student": .string("Dov"), "follow_up": .string("not_ready"),
                                 "not_ready_reason": .string("present_again")])
                    ])
                ]),
                .object(["lesson": .string("Bead Frame"), "student_names": .array([.string("Etty")])])
            ])])
        }
        let stored = UpNextLedger.synced.read(UpNextLedger.presentAgainKey)
        #expect(!stored.contains { $0.hasPrefix(dovID + "|") }, "nothing of the refused call is left")
    }
}
