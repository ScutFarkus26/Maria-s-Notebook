// ClassGridEngine+Strands.swift
// The Class Grid's By strand view (plan "Library essentials", Step 7; mockup
// board 3): one row per child, one column per strand of an area, each cell
// where she is in that strand ("3 of 8"), with her current Up next strand
// marked. Claude's `class_progress` view `by_strand` prints the same grid.
//
// A lesson counts as had once the Class Grid's ladder has her at Presented
// or beyond (`ChecklistDisplayStatus.resolve` through `cells(input:)`), so a
// mastery mark with no presentation counts, as it does on the Checklist.
// Notes for you and merged-away lessons are never in the snapshot
// (`CurriculumMapLoader` reads `givablePredicate`), so they never count.
//
// Pure: the caller passes the strands' order (`ClassGridStrandOrder`) and the
// children's current strands (`ClassGridStrandPicks`).

import Foundation

extension ClassGridEngine {

    /// One strand of the area: its lessons in taught order.
    struct StrandColumn: Identifiable, Hashable, Sendable {
        /// "" for the area's lessons filed under no strand.
        let name: String
        let lessons: [CurriculumLessonRef]
        var id: String { filingKey(name) }
        var title: String { name.isEmpty ? "Other" : name }
    }

    /// How far a child is in one strand.
    enum StrandProgress: Hashable, Sendable { case notStarted, started, done }

    /// Where a child is in one strand.
    struct StrandCell: Hashable, Sendable {
        let had: Int
        let total: Int
        /// The first lesson in taught order she hasn't had.
        let next: CurriculumLessonRef?
        /// It is her current Up next strand.
        let isCurrent: Bool

        var progress: StrandProgress {
            if total > 0, had >= total { return .done }
            return had == 0 ? .notStarted : .started
        }

        /// "3/8", as the text grid prints it.
        var fraction: String { "\(had)/\(total)" }

        /// The screen's label: "Done", "3 of 8", or "–" for a strand not
        /// started that isn't hers now.
        var label: String {
            switch progress {
            case .done: "Done"
            case .notStarted where !isCurrent: "–"
            default: "\(had) of \(total)"
            }
        }
    }

    /// A child's Up next in the area.
    enum StrandUpNext: Hashable, Sendable {
        /// Her current strand here, with her next lesson in it.
        case strand(name: String, next: String?)
        /// She is on Up next's line but has no strand in this subject.
        case pick
        /// Her current strand is in another area of the subject (History
        /// for Geography), or the area isn't one Up next plans.
        case elsewhere
    }

    struct StrandGridRow: Identifiable, Hashable, Sendable {
        let student: CurriculumStudentRef
        let cells: [StrandCell]
        /// Nil when she isn't on Up next's line.
        let upNext: StrandUpNext?
        var id: UUID { student.id }
    }

    struct StrandGrid: Hashable, Sendable {
        let area: String
        let columns: [StrandColumn]
        let rows: [StrandGridRow]
    }

    /// The area's strand grid. `order` is its strand names in taught order
    /// ("" for the unfiled lessons); `students` the children
    /// to show, in order; `current` each child on Up next's line → her
    /// current strand names in this area (empty: none in the subject;
    /// absent: not on the line); `elsewhere` the children whose current
    /// strand in the subject is in another area.
    static func strandGrid(
        area: String, order: [String], input: CurriculumMapInput, students: [CurriculumStudentRef],
        current: [UUID: [String]], elsewhere: Set<UUID> = []
    ) -> StrandGrid {
        let areaKey = filingKey(area)
        let areaLessons = input.lessons.filter { filingKey($0.area) == areaKey }
        var columns: [StrandColumn] = []
        var seen = Set<String>()
        for name in order {
            let unfiled = name.trimmed().isEmpty
            let key = unfiled ? "" : filingKey(name)
            guard seen.insert(key).inserted else { continue }
            let lessons = areaLessons.filter { filingKey($0.sequence) == key }.sorted(by: precedes)
            guard !lessons.isEmpty else { continue }
            columns.append(StrandColumn(name: unfiled ? "" : name.trimmed(), lessons: lessons))
        }
        // A strand the order doesn't name (a new one) goes last, by name.
        let named = Set(columns.map(\.id))
        let leftover = Set(areaLessons.map { filingKey($0.sequence) }).subtracting(named)
        for key in leftover.sorted() {
            let lessons = areaLessons.filter { filingKey($0.sequence) == key }.sorted(by: precedes)
            if let first = lessons.first { columns.append(StrandColumn(name: first.sequence, lessons: lessons)) }
        }

        let cells = self.cells(input: input, lessons: Set(areaLessons.map(\.id)))
        let rows = students.map { student -> StrandGridRow in
            let mine = cells[student.id] ?? [:]
            let currentKeys = Set((current[student.id] ?? []).map(filingKey))
            let strandCells = columns.map { column -> StrandCell in
                let had = column.lessons.filter { (mine[$0.id]?.state ?? .notReady) >= .presented }
                let hadIDs = Set(had.map(\.id))
                return StrandCell(
                    had: had.count, total: column.lessons.count,
                    next: column.lessons.first { !hadIDs.contains($0.id) },
                    isCurrent: currentKeys.contains(column.id)
                )
            }
            return StrandGridRow(
                student: student, cells: strandCells,
                upNext: upNext(for: student.id, columns: columns, cells: strandCells, current: current,
                               elsewhere: elsewhere)
            )
        }
        return StrandGrid(area: area, columns: columns, rows: rows)
    }

    private static func upNext(
        for studentID: UUID, columns: [StrandColumn], cells: [StrandCell], current: [UUID: [String]],
        elsewhere: Set<UUID>
    ) -> StrandUpNext? {
        guard current[studentID] != nil else { return nil }
        if let index = cells.firstIndex(where: \.isCurrent) {
            return .strand(name: columns[index].title, next: cells[index].next?.name)
        }
        return elsewhere.contains(studentID) ? .elsewhere : .pick
    }

    // MARK: - As text

    /// The grid as text for Claude: a line per strand (its number and
    /// lesson count), then a line per child, cells "3/8", her current strand
    /// starred and her next lesson in it named.
    static func strandGridText(_ grid: StrandGrid, name: (CurriculumStudentRef) -> String) -> String {
        guard !grid.columns.isEmpty else { return "\(grid.area) has no strands with lessons to give." }
        var lines = ["\(grid.area) by strand: rows are children, columns are strands; a cell is lessons had "
            + "of the strand's lessons (notes for you and merged lessons left out). * marks a child's current "
            + "Up next strand."]
        lines.append("Strands: " + grid.columns.enumerated().map { index, column in
            "\(index + 1) \(column.title) (\(column.lessons.count))"
        }.joined(separator: " · "))
        lines.append("")
        for row in grid.rows {
            let cells = row.cells.enumerated().map { index, cell in
                "\(index + 1) \(cell.fraction)\(cell.isCurrent ? "*" : "")"
            }.joined(separator: " · ")
            var line = "\(name(row.student)): \(cells)"
            switch row.upNext {
            case .strand(let strand, let next)?:
                line += " — Up next: \(strand)" + (next.map { ", next \($0)" } ?? ", finished")
            case .pick?: line += " — Up next: no strand picked"
            case .elsewhere?, nil: break
            }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }
}
