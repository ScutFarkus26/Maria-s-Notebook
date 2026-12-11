// WorkChart.swift
// The work chart under Lessons & Work › Work › Chart: one row per enrolled
// child, her open practice and follow-up work in four columns by area (Math
// & Geometry, Language, Cultural, Other), and the age of her oldest open
// item. Pure values and one grouping function, so the rules are tested
// without a store or a screen (`WorkChartTests`); `WorkChartView` draws it
// and `WorkChartPrinting` makes the page.
//
// What counts: open practice (`practiceLesson`, and untagged work, which
// every screen shows as Practice) and follow-up (`followUpAssignment`)
// items. Projects and reports are left out, and so is a group's shared row
// (`isSharedRow`): each child's own copy is the one on her line.

import Foundation

nonisolated enum WorkChart {

    /// The chart's area columns, in order.
    enum Area: String, CaseIterable, Identifiable, Sendable {
        case mathGeometry, language, cultural, other

        var id: String { rawValue }

        var title: String {
            switch self {
            case .mathGeometry: "Math & Geometry"
            case .language: "Language"
            case .cultural: "Cultural"
            case .other: "Other"
            }
        }
    }

    /// The chart's level filter.
    enum LevelFilter: String, CaseIterable, Identifiable, Sendable {
        case all, upper, adolescent

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: "All"
            case .upper: "Upper"
            case .adolescent: "Adolescent"
            }
        }

        func includes(_ level: CDStudent.Level) -> Bool {
            switch self {
            case .all: true
            case .upper: level == .upper
            case .adolescent: level == .adolescent
            }
        }
    }

    /// Practice or follow-up: told apart on the chart by a symbol and a word,
    /// not only by color.
    enum Kind: String, Sendable {
        case practice, followUp

        var title: String { self == .practice ? "Practice" : "Follow-up" }
        var systemImage: String { self == .practice ? "repeat" : "text.badge.plus" }
    }

    /// One child, as the chart needs her.
    struct Child: Sendable, Equatable {
        let id: UUID
        let name: String
        let level: CDStudent.Level
    }

    /// One open work row, as the chart needs it.
    struct Work: Sendable, Equatable {
        let id: UUID
        /// The row's student id string (`CDWorkModel.studentID`).
        let studentID: String
        /// The kind screens show (`CDWorkModel.displayKind`).
        let kind: WorkKind
        let isSharedRow: Bool
        /// Its lesson's library area, nil with no lesson.
        let libraryArea: String?
        let lessonName: String?
        let title: String
        /// Calendar days since it was made (`OpenWorkGrid.ageDays`).
        let ageDays: Int
        /// Whether Mastered can be answered: the row names a lesson and a child.
        let canMaster: Bool
    }

    /// One item in a cell.
    struct Item: Identifiable, Sendable, Equatable {
        let id: UUID
        let kind: Kind
        let title: String
        let ageDays: Int
        let canMaster: Bool
    }

    /// One child's line.
    struct Row: Identifiable, Sendable, Equatable {
        let id: UUID
        let name: String
        /// Each area's items, oldest first. An area with none is absent.
        let cells: [Area: [Item]]
        /// Days since her oldest open item was made; nil when she has none.
        let oldestDays: Int?

        var isEmpty: Bool { cells.values.allSatisfy(\.isEmpty) }

        func items(in area: Area) -> [Item] { cells[area] ?? [] }
    }

    // MARK: - Building

    /// One row per child the filter keeps, in the order given, each with her
    /// open practice and follow-up by area. `search` narrows by name.
    @MainActor
    static func rows(
        children: [Child], works: [Work], level: LevelFilter, search: String = ""
    ) -> [Row] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        var byChild: [String: [Work]] = [:]
        for work in works where !work.isSharedRow {
            guard kind(of: work.kind) != nil,
                  let owner = UUID(uuidString: work.studentID.trimmingCharacters(in: .whitespaces))
            else { continue }
            byChild[owner.uuidString, default: []].append(work)
        }
        return children.compactMap { child in
            guard level.includes(child.level) else { return nil }
            if !query.isEmpty, !child.name.localizedCaseInsensitiveContains(query) { return nil }
            let hers = byChild[child.id.uuidString] ?? []
            var cells: [Area: [Item]] = [:]
            for work in hers {
                guard let kind = kind(of: work.kind) else { continue }
                let item = Item(
                    id: work.id, kind: kind,
                    title: displayTitle(work.title, lessonName: work.lessonName, kind: kind),
                    ageDays: work.ageDays, canMaster: work.canMaster
                )
                cells[area(forLibraryArea: work.libraryArea), default: []].append(item)
            }
            for area in cells.keys {
                cells[area]?.sort { lhs, rhs in
                    lhs.ageDays != rhs.ageDays
                        ? lhs.ageDays > rhs.ageDays
                        : lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
                }
            }
            return Row(id: child.id, name: child.name, cells: cells, oldestDays: hers.map(\.ageDays).max())
        }
    }

    /// The chart's kind for a work kind, nil for one it leaves out.
    static func kind(of kind: WorkKind) -> Kind? {
        switch kind {
        case .practiceLesson: .practice
        case .followUpAssignment: .followUp
        case .research, .report, .bookClub: nil
        }
    }

    /// The column a lesson's library area goes in, read through the child's
    /// area strip (`StudentAreaStrip`, which files Botany and Zoology under
    /// Biology): Math and Geometry together, Language, Biology, Geography
    /// and History as Cultural with the library's other cultural names,
    /// else Other. No area is Other.
    @MainActor
    static func area(forLibraryArea libraryArea: String?) -> Area {
        let raw = (libraryArea ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch StudentAreaStrip.area(forLibraryArea: raw) {
        case "Math", "Geometry": return .mathGeometry
        case "Language": return .language
        case .some: return .cultural
        case nil: return otherCulturalAreas.contains(raw.lowercased()) ? .cultural : .other
        }
    }

    /// Cultural names the area strip doesn't file.
    private static let otherCulturalAreas: Set<String> = ["science", "cultural"]

    /// What a chip says: the follow-up's own words, or the lesson. A title
    /// that is only the default ("Practice: <lesson>", "Follow up: <lesson>")
    /// gives the lesson, since the chip already says which kind it is.
    static func displayTitle(_ title: String, lessonName: String?, kind: Kind) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let lesson = lessonName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        for prefix in ["Practice: ", "Follow up: ", "Follow-up: "] where trimmed.hasPrefix(prefix) {
            let rest = String(trimmed.dropFirst(prefix.count))
            if lesson.isEmpty || rest.caseInsensitiveCompare(lesson) == .orderedSame { return rest }
        }
        if !trimmed.isEmpty, kind == .followUp || lesson.isEmpty { return trimmed }
        return lesson.isEmpty ? "Untitled work" : lesson
    }

    /// "Today", "1 day", "12 days".
    static func ageLine(_ days: Int) -> String {
        switch days {
        case ..<1: "Today"
        case 1: "1 day"
        default: "\(days) days"
        }
    }
}
