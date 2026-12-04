//
//  MCPNotebookTools+StrandGrid.swift
//  Cosmic Daybook
//
//  `class_progress` view `by_strand` (plan "Library essentials", Step 7):
//  the Class Grid's By strand view as text, so a term summary is one call.
//  Rows are children, columns the area's strands in taught order, cells
//  "3/8" (lessons had of the strand's lessons, by the Class Grid's ladder:
//  a mastery mark counts), each child's current Up next strand starred.
//  The same engine function draws the screen (`ClassGridEngine.strandGrid`).
//

import CoreData
import Foundation

extension MCPNotebookTools {

    static func classByStrandTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "class_by_strand",
            title: "Class by Strand",
            description: "Where every enrolled child is in each strand of one area, as a grid: a row per "
                + "child, a column per strand in the album's taught order, each cell \"3/8\" (lessons had of "
                + "the strand's lessons; notes for you and merged lessons left out). A star marks the child's "
                + "current Up next strand, and each row ends with her next lesson in it, or that she has no "
                + "strand picked. The Class Grid's By strand view; use it for end-of-term summaries. "
                + "Pick a strand for a child with set_strand.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "area": ["type": "string", "description": "The area (album), e.g. Geometry"]
                ],
                "required": ["area"]
            ],
            annotations: .readOnly,
            handler: { arguments in
                try describeClassByStrand(arguments: arguments, in: context())
            }
        )
    }

    static func describeClassByStrand(
        arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> String {
        let area = try resolveArea(try requireString(arguments, "area"), from: allCurriculumLessons(in: modelContext))
        let input = CurriculumMapLoader.snapshot(in: modelContext)
        let hidden = TestStudentsFilter.normalizedHiddenNames()
        let students = input.students
            .filter { $0.isEnrolled && !hidden.contains($0.fullName.normalizedForComparison()) }
            .sorted(by: enrollmentOrder)
        guard !students.isEmpty else { return "No enrolled students." }
        let areaLessons = input.lessons.filter { sameFiling($0.area, area) }
        let order = ClassGridStrandOrder.strandNames(
            in: area, lessons: areaLessons, strands: input.strandPlaces(inArea: area)
        )
        let current = ClassGridStrandPicks.current(area: area, in: modelContext)
        let grid = ClassGridEngine.strandGrid(
            area: area, order: order, input: input, students: students,
            current: current.strands, elsewhere: current.elsewhere
        )
        return ClassGridEngine.strandGridText(grid) {
            StudentFormatter.displayName(firstName: $0.firstName, lastName: $0.lastName)
        }
    }
}
