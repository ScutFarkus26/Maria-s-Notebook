import Foundation
import Testing
@testable import CosmicDaybook

/// The work chart's rules (`WorkChart`): the area columns, the level filter,
/// what is left out (projects, reports, a group's shared row, a child not
/// enrolled), the oldest item's age and what a chip says.
@Suite("Work chart")
@MainActor
struct WorkChartTests {
    private let maya = WorkChart.Child(id: UUID(), name: "Maya S", level: .upper)
    private let theo = WorkChart.Child(id: UUID(), name: "Theo L", level: .adolescent)
    private let ora = WorkChart.Child(id: UUID(), name: "Ora K", level: .upper)

    private func work(
        _ child: WorkChart.Child, _ kind: WorkKind = .practiceLesson, area: String? = "Math",
        lesson: String? = "Checkerboard", title: String = "", age: Int = 1, shared: Bool = false
    ) -> WorkChart.Work {
        WorkChart.Work(
            id: UUID(), studentID: child.id.uuidString, kind: kind, isSharedRow: shared,
            libraryArea: area, lessonName: lesson, title: title, ageDays: age, canMaster: lesson != nil
        )
    }

    @Test("Areas: Math and Geometry together, Language, the cultural albums, everything else Other")
    func areaColumns() {
        #expect(WorkChart.area(forLibraryArea: "Math") == .mathGeometry)
        #expect(WorkChart.area(forLibraryArea: " geometry ") == .mathGeometry)
        #expect(WorkChart.area(forLibraryArea: "Mathematics") == .mathGeometry)
        #expect(WorkChart.area(forLibraryArea: "Language") == .language)
        for cultural in ["Biology", "Botany", "Zoology", "Geography", "History", "Science"] {
            #expect(WorkChart.area(forLibraryArea: cultural) == .cultural, "\(cultural)")
        }
        #expect(WorkChart.area(forLibraryArea: "Art") == .other)
        #expect(WorkChart.area(forLibraryArea: "Parsha") == .other)
        #expect(WorkChart.area(forLibraryArea: "") == .other)
        #expect(WorkChart.area(forLibraryArea: nil) == .other)
    }

    @Test("Each item lands in its area's cell, oldest first, with its kind")
    func itemsByArea() throws {
        let works = [
            work(maya, area: "Math", lesson: "Checkerboard", age: 3),
            work(maya, area: "Geometry", lesson: "Lines", age: 9),
            work(maya, .followUpAssignment, area: "History", lesson: "Timeline", title: "Draw the timeline", age: 5),
            work(maya, area: "Art", lesson: "Color wheel", age: 1)
        ]
        let row = try #require(WorkChart.rows(children: [maya], works: works, level: .all).first)
        #expect(row.items(in: .mathGeometry).map(\.title) == ["Lines", "Checkerboard"])
        #expect(row.items(in: .language).isEmpty)
        let cultural = try #require(row.items(in: .cultural).first)
        #expect(cultural.kind == .followUp)
        #expect(cultural.title == "Draw the timeline")
        #expect(row.items(in: .other).map(\.title) == ["Color wheel"])
        #expect(row.oldestDays == 9)
    }

    @Test("Projects, reports and a group's shared row are left out; so is a child not on the roster")
    func exclusions() throws {
        let stranger = WorkChart.Child(id: UUID(), name: "Gone", level: .upper)
        let works = [
            work(maya, .report, age: 30),
            work(maya, .research, age: 20),
            work(maya, age: 40, shared: true),
            work(stranger, age: 50),
            work(maya, .followUpAssignment, age: 2)
        ]
        let rows = WorkChart.rows(children: [maya], works: works, level: .all)
        #expect(rows.count == 1)
        let row = try #require(rows.first)
        #expect(row.items(in: .mathGeometry).count == 1)
        #expect(row.items(in: .mathGeometry).first?.kind == .followUp)
        #expect(row.oldestDays == 2, "the left-out rows don't count toward the oldest")
    }

    @Test("A child with nothing open still has her line, with no oldest age")
    func nothingOpen() throws {
        let rows = WorkChart.rows(children: [maya, ora], works: [work(maya, age: 4)], level: .all)
        #expect(rows.map(\.name) == ["Maya S", "Ora K"])
        let empty = try #require(rows.last)
        #expect(empty.isEmpty)
        #expect(empty.oldestDays == nil)
    }

    @Test("The level filter keeps Upper or Adolescent children; All keeps everyone; search narrows by name")
    func levelFilterAndSearch() {
        let children = [maya, theo, ora]
        #expect(WorkChart.rows(children: children, works: [], level: .all).count == 3)
        #expect(WorkChart.rows(children: children, works: [], level: .upper).map(\.name) == ["Maya S", "Ora K"])
        #expect(WorkChart.rows(children: children, works: [], level: .adolescent).map(\.name) == ["Theo L"])
        #expect(WorkChart.rows(children: children, works: [], level: .all, search: "theo").map(\.name) == ["Theo L"])
    }

    @Test("Only the Work half offers the Board and the Chart, between Open and History")
    func chartChoice() {
        #expect(WorkspaceList.choices(in: .work) == [.open, .board, .chart, .history])
        #expect(WorkspaceList.board.title(in: .work) == "Board")
        #expect(WorkspaceList.resolved(rawValue: "board") == .board)
        #expect(WorkspaceList.board.searchPrompt(in: .work) == WorkspaceKind.work.searchPrompt)
        #expect(WorkspaceList.choices(in: .presentations) == [.open, .history])
        #expect(WorkspaceList.chart.title(in: .work) == "Chart")
        #expect(WorkspaceList.resolved(rawValue: "chart") == .chart)
    }

    @Test("A chip says the lesson for a default title, the guide's words for a follow-up")
    func chipTitles() {
        #expect(WorkChart.displayTitle("Practice: Lines", lessonName: "Lines", kind: .practice) == "Lines")
        #expect(WorkChart.displayTitle("", lessonName: "Lines", kind: .practice) == "Lines")
        #expect(WorkChart.displayTitle("Follow up: Lines", lessonName: "Lines", kind: .followUp) == "Lines")
        #expect(WorkChart.displayTitle("Write five sentences", lessonName: "Lines", kind: .followUp)
            == "Write five sentences")
        #expect(WorkChart.displayTitle("", lessonName: nil, kind: .followUp) == "Untitled work")
        #expect(WorkChart.ageLine(0) == "Today")
        #expect(WorkChart.ageLine(1) == "1 day")
        #expect(WorkChart.ageLine(12) == "12 days")
    }
}
