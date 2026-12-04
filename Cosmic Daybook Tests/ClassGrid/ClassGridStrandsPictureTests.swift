import SwiftUI
import Testing
@testable import CosmicDaybook

/// The Class Grid's By Strand view (plan "Library essentials", Step 7; mockup
/// board 3), drawn from its real table, pill and key views with
/// `ImageRenderer`: board 3's Geometry, and a wide area of sixteen strands, in
/// light and dark. With `LIBRARY_PICTURES` set (pass
/// `TEST_RUNNER_LIBRARY_PICTURES=<folder>`) the pictures are saved there.
@Suite("Class Grid by strand pictures")
@MainActor
struct ClassGridStrandsPictureTests {

    private func student(_ name: String) -> CurriculumStudentRef {
        CurriculumStudentRef(
            id: UUID(), firstName: name, lastName: "", nickname: nil, levelRaw: "upper",
            dateStarted: nil, isEnrolled: true
        )
    }

    /// A child: her lessons had per strand and her current strand (nil: she
    /// has none, so "Pick a strand").
    private struct Row {
        let name: String
        let had: [Int]
        let current: String?
        init(_ name: String, _ had: [Int], _ current: String?) {
            self.name = name
            self.had = had
            self.current = current
        }
    }

    /// Strands with their lesson counts, and the children.
    private func grid(area: String, strands: [(String, Int)], rows: [Row]) -> ClassGridEngine.StrandGrid {
        var lessons: [CurriculumLessonRef] = []
        for (strand, count) in strands {
            for number in 1...count {
                lessons.append(CurriculumLessonRef(
                    id: UUID(), name: "\(strand) \(number)", area: area, sequence: strand, section: "",
                    orderInSequence: number, sortIndex: lessons.count, greatLessonRaw: nil, isStory: false,
                    isKeyLesson: false
                ))
            }
        }
        let children = rows.map { student($0.name) }
        var input = CurriculumMapInput(lessons: lessons, students: children)
        var current: [UUID: [String]] = [:]
        for (child, row) in zip(children, rows) {
            for (index, had) in row.had.enumerated() where had > 0 {
                let strand = strands[index].0
                for lesson in lessons.filter({ $0.sequence == strand }).prefix(had) {
                    input.presentations.append(CurriculumPresentationRef(
                        id: UUID(), lessonID: lesson.id, studentIDs: [child.id],
                        presentedAt: Date(timeIntervalSince1970: 1_779_000_000), confirmedStudentIDs: []
                    ))
                }
            }
            current[child.id] = row.current.map { [$0] } ?? []
        }
        return ClassGridEngine.strandGrid(
            area: area, order: strands.map(\.0), input: input, students: children, current: current
        )
    }

    /// Board 3's Geometry, with its sample names.
    private var geometry: ClassGridEngine.StrandGrid {
        grid(
            area: "Geometry",
            strands: [("Lines", 3), ("Angles", 12), ("Polygons", 8), ("Equivalence", 11), ("Area", 9),
                      ("Circle", 6), ("Solids", 21)],
            rows: [
                Row("Ari", [2, 4, 0, 0, 0, 0, 0], "Lines"), Row("Lena", [2, 3, 0, 0, 0, 0, 0], "Lines"),
                Row("Tova", [2, 0, 1, 0, 0, 0, 0], "Lines"), Row("Micah", [3, 1, 0, 0, 0, 0, 0], "Angles"),
                Row("Noa", [3, 1, 0, 0, 0, 0, 0], "Angles"), Row("Eli", [3, 12, 3, 0, 4, 0, 0], "Area"),
                Row("Shira", [3, 12, 8, 2, 5, 0, 0], "Area"), Row("Yoni", [3, 6, 0, 0, 0, 0, 0], nil),
                Row("Maya", [3, 12, 8, 11, 9, 5, 0], "Circle"), Row("Dov", [1, 0, 0, 0, 0, 0, 0], nil)
            ]
        )
    }

    /// A wide area: sixteen strands, so the grid runs past the window.
    private var wide: ClassGridEngine.StrandGrid {
        let strands = (1...16).map { ("Strand \($0)", 2 + $0 % 5) }
        return grid(
            area: "Language", strands: strands,
            rows: ["Ari", "Lena", "Tova", "Micah"].enumerated().map { index, name in
                Row(name, strands.indices.map { $0 <= index * 3 ? strands[$0].1 : 0 }, "Strand \(index * 3 + 2)")
            }
        )
    }

    private func page(_ grid: ClassGridEngine.StrandGrid) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ClassGridStrandsTable(
                grid: grid, name: { $0.firstName },
                cell: { row, index in ClassGridStrandPill(cell: row.cells[index]) },
                upNext: { row in ClassGridStrandUpNextLabel(upNext: row.upNext) }
            )
            .padding(12)
            Divider()
            ClassGridStrandsKey()
        }
        .fixedSize()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.Colors.paneBackground)
    }

    @Test("By Strand draws in light and dark: board 3's Geometry and a wide area")
    func draws() throws {
        let geometry = geometry
        #expect(geometry.rows.first { $0.student.firstName == "Eli" }?.cells.map(\.label)
            == ["Done", "Done", "3 of 8", "–", "4 of 9", "–", "–"])
        #expect(geometry.rows.first { $0.student.firstName == "Yoni" }?.upNext == .pick)
        // Wide enough for the key's one line (the screen scrolls it).
        let geometryWidth: CGFloat = 1_000
        let wideWidth: CGFloat = 140 + 92 * 16 + 170 + 24
        for scheme in [ColorScheme.light, .dark] {
            #expect(try save(page(geometry), named: "By strand Geometry", scheme: scheme, width: geometryWidth) != nil)
            try save(page(wide), named: "By strand wide area", scheme: scheme, width: wideWidth)
        }
    }

    @discardableResult
    private func save(_ view: some View, named name: String, scheme: ColorScheme, width: CGFloat) throws -> Data? {
        let data = LessonTimePictures.png(view, scheme: scheme, width: width)
        if let folder, let data {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: folder.appendingPathComponent("\(name)-\(scheme == .dark ? "dark" : "light").png"))
        }
        return data
    }

    private var folder: URL? {
        ProcessInfo.processInfo.environment["LIBRARY_PICTURES"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }
}
