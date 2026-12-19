// WorkBoardView.swift
// Work › Board (2026-12-18): the class's work in four columns, Just given,
// Working on it, Needs a check and Done this week (`WorkBoardRules`). The
// Work page's kind chips and the workspace's search field narrow it. A card's
// circle is the Done button; its menu moves it to another column, through
// `WorkLogService` like every status change. Wide screens fit the four
// columns side by side; an iPhone scrolls across them.

import CoreData
import SwiftUI

struct WorkBoardView: View {
    /// Every open work item, from the workspace's own fetch.
    let openWork: [CDWorkModel]
    /// Whose each open row is, built by the workspace with its partition.
    let ownership: WorkOwnership.Reader
    /// The enrolled roster, in the order the rest of the app lists it.
    let roster: [CDStudent]
    let lessonsByID: [UUID: CDLesson]
    let searchText: String
    let onOpenWork: (CDWorkModel) -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator
    @Environment(\.dependencies) private var dependencies
    /// The window's: a tick or a move goes on Edit › Undo (⌘Z) as well as the toast.
    @Environment(\.undoManager) private var undoManager

    /// The Work page's chip, shared with the children's lists.
    @SceneStorage("WorkPage.filter") private var filterRaw: String = ChildrenWorkRules.Filter.all.rawValue

    /// Work closed since this week's Monday: Done this week. The bound moves
    /// on a new day (`updateClosedBound`).
    @FetchRequest(fetchRequest: WorkBoardView.closedRequest(since: Date()))
    private var closedWork: FetchedResults<CDWorkModel>
    /// Whose each closed row is. Built when the closed rows change, never in
    /// a `body` pass: it fetches the rows on their lessons.
    @State private var closedOwnership = WorkOwnership.Reader(rows: [])

    private var filter: ChildrenWorkRules.Filter {
        ChildrenWorkRules.Filter(rawValue: filterRaw) ?? .all
    }

    var body: some View {
        let now = Date()
        let calendar = AppCalendar.shared
        let closed = Array(closedWork).uniqueByID
        let board = WorkBoard(
            openWork: openWork, closedWork: closed,
            ownership: ownership, closedOwnership: closedOwnership,
            roster: roster, lessonsByID: lessonsByID,
            filter: filter, searchText: searchText, now: now, calendar: calendar
        )
        VStack(spacing: 0) {
            WorkKindChips(filterRaw: $filterRaw)
                .padding(.horizontal, 16)
            Divider()
            columns(board, now: now, calendar: calendar)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Garden.paper)
        .onAppear(perform: updateClosedBound)
        .onCalendarDayChange(perform: updateClosedBound)
        .onChange(of: closed.map(\.objectID), initial: true) {
            closedOwnership = WorkOwnership.Reader(covering: closed, in: viewContext)
        }
    }

    // MARK: - Columns

    private func columns(_ board: WorkBoard, now: Date, calendar: Calendar) -> some View {
        GeometryReader { proxy in
            let width = Self.columnWidth(fitting: proxy.size.width)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: Self.gap) {
                    ForEach(WorkBoardRules.Column.allCases) { column in
                        WorkBoardColumnView(
                            column: column,
                            hint: WorkBoardRules.hint(for: column, now: now, calendar: calendar),
                            cards: board.cards(in: column),
                            onOpen: onOpenWork,
                            onMove: move
                        )
                        .frame(width: width)
                        .frame(maxHeight: .infinity, alignment: .top)
                    }
                }
                .padding(Self.gap)
                .frame(height: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
    }

    private static let gap: CGFloat = 10

    /// The four columns share the width when each gets at least 230 points;
    /// narrower (an iPhone), a column is most of the screen and the board
    /// scrolls across, with the next column peeking in.
    static func columnWidth(fitting width: CGFloat) -> CGFloat {
        let count = CGFloat(WorkBoardRules.Column.allCases.count)
        let shared = (width - gap * (count + 1)) / count
        return shared >= 230 ? shared : max(240, min(320, width - 64))
    }

    // MARK: - Writes

    /// Logs a card's rows into `column`'s status: the tick (Done, the Work
    /// page's Done button), or a move from the card's menu. It reaches every
    /// row on the card, as the card names every child on it: a book club's
    /// tick closes it for everyone still reading, and a report's tick marks
    /// it presented, where the Work page under one child offers Open or Next
    /// stage instead. The toast's Undo and Edit › Undo take it back.
    private func move(_ card: WorkBoard.Card, to column: WorkBoardRules.Column) {
        guard let status = column.status else { return }
        WorkPageLog(
            context: viewContext, saveCoordinator: saveCoordinator,
            toasts: dependencies.toastService, undoManager: undoManager
        ).log(card.rows, as: status) { count in
            WorkBoardRules.moveToast(to: column, count: count)
        }
    }

    // MARK: - Done this week's fetch

    static func closedRequest(since now: Date) -> NSFetchRequest<CDWorkModel> {
        let request = CDFetchRequest(CDWorkModel.self)
        request.predicate = closedPredicate(since: now)
        request.sortDescriptors = [NSSortDescriptor(keyPath: \CDWorkModel.completedAt, ascending: false)]
        request.relationshipKeyPathsForPrefetching = ["checkIns", "participants", "steps"]
        return request
    }

    private static func closedPredicate(since now: Date) -> NSPredicate {
        let monday = WorkBoardRules.weekStart(now: now, calendar: AppCalendar.shared)
        return NSPredicate(
            format: "statusRaw IN %@ AND completedAt >= %@", WorkStatus.closedRawValues, monday as NSDate
        )
    }

    private func updateClosedBound() {
        closedWork.nsPredicate = Self.closedPredicate(since: Date())
    }
}

// MARK: - A column

private struct WorkBoardColumnView: View {
    let column: WorkBoardRules.Column
    let hint: String
    let cards: [WorkBoard.Card]
    let onOpen: (CDWorkModel) -> Void
    let onMove: (WorkBoard.Card, WorkBoardRules.Column) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(column.title)
                    .font(.scaled(.headline, mac: 15, weight: .heavy))
                Text("\(cards.count)")
                    .font(.scaled(.subheadline, mac: 12, weight: .heavy))
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Text(hint)
                .font(.scaled(.caption, mac: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if cards.isEmpty {
                Text("Nothing here.")
                    .font(.scaled(.subheadline, mac: 13))
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    LazyVStack(spacing: 7) {
                        ForEach(cards) { card in
                            WorkBoardCardView(
                                card: card,
                                onOpen: {
                                    if let first = card.rows.first { onOpen(first) }
                                },
                                onMove: { onMove(card, $0) }
                            )
                        }
                    }
                    .padding(.bottom, 4)
                }
                .scrollIndicators(.automatic)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Garden.sidebar.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
    }
}
