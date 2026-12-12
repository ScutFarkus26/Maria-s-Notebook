import CoreData
import Foundation
import Testing
@testable import CosmicDaybook

/// student_record with no sections gives the essentials (students essentials
/// 2026-12-03, item 10): profile, recent lessons, up next, open work, recent
/// observations and the attendance summary, each under its name.
@Suite("student_record essentials")
@MainActor
struct MCPStudentRecordEssentialsTests {

    private func makeTools() throws -> (record: MCPToolDefinition, context: NSManagedObjectContext) {
        let context = try CoreDataTestHelpers.makeContext()
        let tools = MCPNotebookTools.makeTools(context: { context })
        return (try #require(tools.first { $0.name == "student_record" }), context)
    }

    @Test("Leaving sections out, or passing none, returns the essentials in order")
    func defaultsToTheEssentials() async throws {
        let (record, context) = try makeTools()
        CoreDataTestHelpers.seedStudent(in: context, firstName: "Maya", lastName: "Soto", level: .upper)
        #expect(CoreDataTestHelpers.save(context))

        let output = try await record.handler(["student_name": "Maya"])
        let headings = ["profile", "presentation_history", "up_next", "work", "observations", "attendance"]
        var last = output.startIndex
        for heading in headings {
            let range = try #require(output.range(of: "## \(heading)\n"), "missing \(heading)")
            #expect(range.lowerBound >= last, "\(heading) out of order")
            last = range.lowerBound
        }
        for absent in ["curriculum_map", "meetings", "tracks"] {
            #expect(!output.contains("## \(absent)\n"))
        }
        #expect(try await record.handler(["student_name": "Maya", "sections": []]) == output)
    }

    @Test("profile: level with year in the cycle, birthday, last day and the latest promotion")
    func profileSection() async throws {
        let (record, context) = try makeTools()
        let maya = CoreDataTestHelpers.seedStudent(
            in: context, firstName: "Maya", lastName: "Soto", level: .lower, enrollmentStatus: .withdrawn,
            dateWithdrawn: try CoreDataTestHelpers.day("2026-11-20")
        )
        maya.birthday = try CoreDataTestHelpers.day("2016-03-01")
        let promoted = try CoreDataTestHelpers.day("2025-08-25")
        StudentLevelHistory.change(maya, to: .upper, on: promoted)
        #expect(CoreDataTestHelpers.save(context))

        let profile = try await record.handler(["student_name": "Maya Soto", "sections": ["profile"]])
        #expect(profile.contains("[student id=\(try #require(maya.id).uuidString)] Maya Soto (Maya S)"))
        #expect(profile.contains("Level: \(maya.levelAndYearLong())"))
        #expect(profile.contains("Level: Upper Elementary"))
        #expect(profile.contains("Born 2016-03-01"))
        #expect(profile.contains("Withdrawn; last day was 2026-11-20"))
        #expect(profile.contains("Promoted \(DateFormatters.mediumDate.string(from: promoted)) (Lower → Upper)"))
    }

    @Test("up_next: her earliest planned lesson outside the line, or a plain line when nothing is planned")
    func upNextSection() async throws {
        let (record, context) = try makeTools()
        let dina = CoreDataTestHelpers.seedStudent(
            in: context, firstName: "Dina", lastName: "Older", level: .lower
        )
        // Lower elementary: outside the line (adolescents joined it 2026-12-11).
        CoreDataTestHelpers.seedStudent(in: context, firstName: "Ezra", lastName: "Bloom", level: .lower)
        let lesson = CoreDataTestHelpers.seedLesson(
            in: context, name: "Golden Beads", area: "Math", sequence: "Decimal"
        )
        let day = AppCalendar.addingDays(3, to: AppCalendar.startOfDay(Date()))
        _ = PresentationFactory.makeScheduled(lesson: lesson, students: [dina], scheduledFor: day, context: context)
        #expect(CoreDataTestHelpers.save(context))

        let dinas = try await record.handler(["student_name": "Dina", "sections": ["up_next"]])
        #expect(dinas == "Up next for Dina Older: Golden Beads [lesson id=\(try #require(lesson.id).uuidString)] "
            + "(Math), planned for \(MCPNotebookTools.dayString(day)).")
        let ezras = try await record.handler(["student_name": "Ezra", "sections": ["up_next"]])
        #expect(ezras == "Ezra Bloom has nothing planned next: no Up next pick and no planned lesson.")
    }
}
