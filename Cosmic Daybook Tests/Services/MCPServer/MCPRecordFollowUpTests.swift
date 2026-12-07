import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// Claude's `record_presentation` in the Given sheet's words: `follow_up`
/// makes one follow-up work item, titled from `follow_up_text` (or the
/// child's own `follow_up_detail`), with no due date and no check-in, and her
/// row of the record says Follow-up.
@Suite("MCP record_presentation: follow_up")
@MainActor
struct MCPRecordFollowUpTests {

    @Test("follow_up makes one follow-up item titled from follow_up_text; a child's own detail wins")
    func followUpWithText() async throws {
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
        let output = try await tool.handler([
            "lesson": .string("Checkerboard"),
            "student_names": .array([.string("Ora"), .string("Etty"), .string("Dov")]),
            "follow_up_text": .string("Three two-digit problems"),
            "student_observations": .array([
                .object(["student": .string("Ora"), "follow_up": .string("follow_up")]),
                .object(["student": .string("Etty"), "follow_up": .string("follow_up"),
                         "follow_up_detail": .string("Teach Dov the exchange")])
            ])
        ])
        #expect(output.contains("Ora Levi — follow up"))
        #expect(output.contains("2 work item(s) created."))

        let made = context.safeFetch(CDFetchRequest(CDWorkModel.self)).filter { !$0.isDeleted }
        #expect(made.count == 2)
        let oraWork = try #require(made.first { $0.studentID == ids[0].uuidString })
        #expect(oraWork.kind == .followUpAssignment)
        #expect(oraWork.title == "Three two-digit problems")
        #expect(oraWork.dueAt == nil)
        let ettyWork = try #require(made.first { $0.studentID == ids[1].uuidString })
        #expect(ettyWork.title == "Teach Dov the exchange")
        #expect(context.safeFetch(CDFetchRequest(CDWorkCheckIn.self)).isEmpty)

        let request = CDFetchRequest(CDLessonPresentation.self)
        request.predicate = NSPredicate(format: "lessonID == %@", try #require(lesson.id).uuidString)
        let rows = context.safeFetch(request)
        #expect(rows.first { $0.studentID == ids[0].uuidString }?.outcome == "followUp")
        #expect(rows.first { $0.studentID == ids[1].uuidString }?.outcome == "followUp")
        #expect(rows.first { $0.studentID == ids[2].uuidString }?.outcome == "hadIt")
    }

    @Test("follow_up_work, the older word, is a Follow-up too; follow_up_text titles it")
    func olderWord() async throws {
        let stack = try CoreDataTestHelpers.makeInMemoryStack()
        let context = stack.viewContext
        let tools = MCPNotebookTools.makeTools(context: { context })
        _ = CoreDataTestHelpers.seedLesson(in: context, name: "Lines", area: "Geometry", sequence: "Lines")
        _ = CoreDataTestHelpers.seedStudent(in: context, firstName: "Ora", lastName: "Levi")
        CoreDataTestHelpers.save(context)

        let tool = try #require(tools.first { $0.name == "record_presentation" })
        _ = try await tool.handler([
            "lesson": .string("Lines"),
            "student_names": .array([.string("Ora")]),
            "follow_up_text": .string("Draw three kinds of lines"),
            "student_observations": .array([
                .object(["student": .string("Ora"), "follow_up": .string("follow_up_work")])
            ])
        ])
        let made = context.safeFetch(CDFetchRequest(CDWorkModel.self)).filter { !$0.isDeleted }
        #expect(made.map(\.title) == ["Draw three kinds of lines"])
        #expect(context.safeFetch(CDFetchRequest(CDLessonPresentation.self)).first?.outcome == "followUp")
    }

    @Test("The schema offers follow_up and follow_up_text, in the batch items too")
    func schema() throws {
        let schema = MCPNotebookTools.recordPresentationSchema
        let properties = try #require(schema.objectValue?["properties"]?.objectValue)
        #expect(properties["follow_up_text"] != nil)
        let items = try #require(properties["presentations"]?.objectValue?["items"]?.objectValue)
        let batch = try #require(items["properties"]?.objectValue)
        #expect(batch["follow_up_text"] != nil)
        #expect(MCPNotebookTools.FollowUpArgument(rawValue: "follow_up")?.outcome == .followUpWork)
    }
}
