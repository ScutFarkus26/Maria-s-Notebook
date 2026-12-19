// WorkBoard.swift
// What Work › Board shows, worked out once per pass from the open work and
// the work closed lately: the cards in each column under the chosen kind
// chip and the search field. The rules are `WorkBoardRules`; this reads the
// rows into them.
//
// One card is one piece of work as the guide gave it: linked copies of one
// assignment (a lesson's practice given to three children is three rows)
// that sit in the same column are one card naming the three. A copy checked
// or finished ahead of the others has its own card in its own column. A row
// several children share (a book club, a project) is one card naming the
// children whose part is still open.

import CoreData
import Foundation

struct WorkBoard {

    struct Card: Identifiable {
        let id: String
        let column: WorkBoardRules.Column
        /// The rows the card stands for: one, or the linked copies in its column.
        let rows: [CDWorkModel]
        let title: String
        let kind: WorkKind
        /// "Avigail G, Toba F", in roster order.
        let children: String
        let count: String?
        let dateLine: WorkBoardRules.DateLine?
        /// What the column sorts by: when it was given, or for Done this
        /// week when it was closed.
        fileprivate let sortDate: Date?
    }

    /// The children on screen, by id: their short names and roster order.
    private struct Roster {
        var names: [UUID: String] = [:]
        var order: [UUID: Int] = [:]

        init(_ students: [CDStudent]) {
            for (index, student) in students.enumerated() {
                guard let id = student.id, order[id] == nil else { continue }
                names[id] = student.shortName
                order[id] = index
            }
        }
    }

    /// The rows of one assignment in one column.
    private struct Group {
        let key: String
        let column: WorkBoardRules.Column
        var rows: [CDWorkModel]
    }

    private(set) var cardsByColumn: [WorkBoardRules.Column: [Card]] = [:]

    func cards(in column: WorkBoardRules.Column) -> [Card] {
        cardsByColumn[column] ?? []
    }

    /// - Parameters:
    ///   - openWork: every open row, from the workspace's fetch.
    ///   - closedWork: rows closed lately; the rules keep those closed since Monday.
    ///   - ownership: whose each open row is, built by the workspace.
    ///   - closedOwnership: whose each closed row is.
    init(
        openWork: [CDWorkModel], closedWork: [CDWorkModel],
        ownership openOwnership: WorkOwnership.Reader, closedOwnership: WorkOwnership.Reader,
        roster students: [CDStudent], lessonsByID: [UUID: CDLesson],
        filter: ChildrenWorkRules.Filter, searchText: String, now: Date, calendar: Calendar
    ) {
        let roster = Roster(students)
        let groups = Self.groups(
            of: openWork + closedWork, openOwnership: openOwnership, closedOwnership: closedOwnership,
            now: now, calendar: calendar
        )
        var byColumn: [WorkBoardRules.Column: [Card]] = [:]
        for group in groups {
            let ownership = group.column == .doneThisWeek ? closedOwnership : openOwnership
            guard let card = Self.card(
                for: group, ownership: ownership, roster: roster, now: now, calendar: calendar
            ), let first = card.rows.first else { continue }
            let lessonName = UUID(uuidString: first.lessonID).flatMap { lessonsByID[$0]?.name } ?? ""
            let searchable = [card.title, lessonName, ChildrenWorkRules.tag(for: first.kind), card.children]
            guard WorkBoardRules.matches(
                kind: first.kind, filter: filter, searchText: searchText, searchable: searchable
            ) else { continue }
            byColumn[group.column, default: []].append(card)
        }
        for column in WorkBoardRules.Column.allCases {
            byColumn[column]?.sort { Self.order($0, $1, newestFirst: column == .doneThisWeek) }
        }
        cardsByColumn = byColumn
    }

    // MARK: - Columns and cards

    /// Each row's column, then the rows of one assignment in one column
    /// together, in the order they came.
    private static func groups(
        of works: [CDWorkModel], openOwnership: WorkOwnership.Reader, closedOwnership: WorkOwnership.Reader,
        now: Date, calendar: Calendar
    ) -> [Group] {
        var groups: [Group] = []
        var indexByKey: [String: Int] = [:]
        var seen = Set<NSManagedObjectID>()
        for work in works where !work.isDeleted && seen.insert(work.objectID).inserted {
            guard let column = WorkBoardRules.column(for: facts(of: work), now: now, calendar: calendar) else {
                continue
            }
            let ownership = work.status.isOpen ? openOwnership : closedOwnership
            let assignment = ownership.isShared(work)
                ? work.objectID.uriRepresentation().absoluteString
                : ownership.assignment(of: work)
            let key = "\(column.rawValue)|\(assignment)"
            if let index = indexByKey[key] {
                groups[index].rows.append(work)
            } else {
                indexByKey[key] = groups.count
                groups.append(Group(key: key, column: column, rows: [work]))
            }
        }
        return groups
    }

    /// The card for one group, or nil when it names only children who have
    /// left. A row naming nobody yet (project work no child has claimed) is
    /// on the board.
    private static func card(
        for group: Group, ownership: WorkOwnership.Reader, roster: Roster, now: Date, calendar: Calendar
    ) -> Card? {
        guard let first = group.rows.first else { return nil }
        let childIDs = children(of: group.rows, column: group.column, ownership: ownership)
        let onRoster = childIDs.filter { roster.names[$0] != nil }
            .sorted { (roster.order[$0] ?? .max) < (roster.order[$1] ?? .max) }
        if !childIDs.isEmpty && onRoster.isEmpty { return nil }

        let trimmed = first.title.trimmed()
        let givenOn = group.rows
            .compactMap { ChildrenWorkRules.givenOn(assignedAt: $0.assignedAt, createdAt: $0.createdAt) }
            .min()
        let dates = WorkBoardRules.Dates(
            givenOn: givenOn,
            dueAt: group.rows.compactMap(\.dueAt).min(),
            completedAt: group.rows.compactMap(\.completedAt).max(),
            isBookClub: first.kind == .bookClub
        )
        return Card(
            id: group.key,
            column: group.column,
            rows: group.rows,
            title: trimmed.isEmpty ? ChildrenWorkRules.tag(for: first.kind) : trimmed,
            kind: first.displayKind,
            children: onRoster.compactMap { roster.names[$0] }.joined(separator: ", "),
            count: WorkBoardRules.countLine(progress(of: first, ownership: ownership)),
            dateLine: WorkBoardRules.dateLine(column: group.column, dates: dates, now: now, calendar: calendar),
            sortDate: group.column == .doneThisWeek ? dates.completedAt : givenOn
        )
    }

    // MARK: - Reading a row

    static func facts(of work: CDWorkModel) -> WorkBoardRules.Facts {
        let checkIns = (work.checkIns?.allObjects as? [CDWorkCheckIn]) ?? []
        return WorkBoardRules.Facts(
            status: work.status,
            givenOn: ChildrenWorkRules.givenOn(assignedAt: work.assignedAt, createdAt: work.createdAt),
            hasCheckIn: checkIns.contains { $0.status == .completed },
            completedAt: work.completedAt
        )
    }

    /// The children a card names: each copy's child, or on a row they share
    /// the children whose part is still open (all of them once it's done).
    private static func children(
        of rows: [CDWorkModel], column: WorkBoardRules.Column, ownership: WorkOwnership.Reader
    ) -> [UUID] {
        var ids: [UUID] = []
        for row in rows {
            let hers = ownership.students(of: row)
            let open = QuietStudentsOrder.openStudentIDs(of: row)
            // An open row whose parts all read finished still names its children.
            let showsAll = column == .doneThisWeek || !hers.contains(where: open.contains)
            for id in (showsAll ? hers : hers.filter(open.contains)) where !ids.contains(id) {
                ids.append(id)
            }
        }
        return ids
    }

    /// Parts on a row several children share, else stages on longer work,
    /// else the row's own steps.
    private static func progress(of work: CDWorkModel, ownership: WorkOwnership.Reader) -> WorkBoardRules.Progress? {
        let named = WorkGrouping.studentIDs(of: work)
        if named.count > 1, ownership.isShared(work) {
            let open = QuietStudentsOrder.openStudentIDs(of: work).count
            return .parts(done: work.status.isClosed ? named.count : max(0, named.count - open), of: named.count)
        }
        if ReportStages.hasStages(work.kind) {
            let titles = ReportStages.titles(of: work)
            let at = ReportStages.currentStage(of: work).map { $0 + 1 } ?? titles.count
            return .stages(at: at, of: titles.count)
        }
        let steps = work.stepProgress
        return steps.total > 0 ? .steps(done: steps.completed, of: steps.total) : nil
    }

    /// Oldest given first (Done this week: latest closed first), undated
    /// last, then by title.
    private static func order(_ lhs: Card, _ rhs: Card, newestFirst: Bool) -> Bool {
        switch (lhs.sortDate, rhs.sortDate) {
        case let (left?, right?) where left != right:
            return newestFirst ? left > right : left < right
        case (.some, nil):
            return true
        case (nil, .some):
            return false
        default:
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }
}
