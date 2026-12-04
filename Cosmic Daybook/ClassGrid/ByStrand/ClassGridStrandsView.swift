// ClassGridStrandsView.swift
// The Class Grid's By strand view (plan "Library essentials", Step 7; mockup
// board 3): one row per child, one column per strand of the chosen area in
// taught order, each cell where she is in the strand ("3 of 8", Done, or –
// for one not started), her current Up next strand filled in, and a last
// column with her next lesson in it, or "Pick a strand" when she has none.
//
// A cell is a menu: make the strand her Up next strand (the same write as
// Today's strand picker), open her next lesson in it in the library, or
// see her work, presentations and notes in it (`StudentSequenceDetailSheet`).
// It replaces the Three Years and Children views (folded 2026-12-04).

import CoreData
import SwiftUI

struct ClassGridStrandsView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(ClassGridScope.self) private var scope
    @Environment(\.appRouter) private var appRouter
    @State private var store = CurriculumMapStore()
    @State private var current = ClassGridStrandPicks.Current()
    @State private var detailTarget: StudentSequenceDetailTarget?

    /// A lesson, presentation, mark or work changes a cell; a strand pick or a
    /// strand's place changes the Up next column or the columns' order.
    nonisolated static let reloadEntityNames: Set<String> = CurriculumMapLoader.watchedEntityNames
        .union(["StrandPick", "Strand"])

    private var area: String { scope.checklistAreaToShow }

    private var grid: ClassGridEngine.StrandGrid? {
        guard let input = store.input, !area.isEmpty else { return nil }
        let areaKey = ClassGridEngine.filingKey(area)
        let order = ClassGridStrandOrder.strandNames(
            in: area, lessons: input.lessons.filter { ClassGridEngine.filingKey($0.area) == areaKey },
            strands: input.strandPlaces(inArea: area)
        )
        return ClassGridEngine.strandGrid(
            area: area, order: order, input: input, students: shownStudents(input),
            current: current.strands, elsewhere: current.elsewhere
        )
    }

    /// The children the grid's filter and search leave, in the roster's order.
    private func shownStudents(_ input: CurriculumMapInput) -> [CurriculumStudentRef] {
        let refs = Dictionary(input.students.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let tokens = scope.searchText.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        return scope.roster.compactMap { student -> CurriculumStudentRef? in
            guard let id = student.id, let ref = refs[id] else { return nil }
            if !scope.childFilterIDs.isEmpty, !scope.childFilterIDs.contains(id) { return nil }
            if !tokens.isEmpty {
                let names = [student.firstName, student.lastName, student.nickname ?? ""]
                    .joined(separator: " ").lowercased()
                guard tokens.allSatisfy(names.contains) else { return nil }
            }
            return ref
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let grid {
                if grid.columns.isEmpty {
                    ContentUnavailableView(
                        "No Strands", systemImage: "square.grid.3x3",
                        description: Text("\(area) has no strands with lessons to give yet.")
                    )
                } else {
                    ScrollView([.horizontal, .vertical]) {
                        ClassGridStrandsTable(
                            grid: grid, name: Self.name,
                            cell: { row, index in cellMenu(row: row, index: index, grid: grid) },
                            upNext: { row in upNextCell(row, grid: grid) }
                        )
                        .padding(12)
                    }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            ClassGridStrandsLegend()
        }
        .task { await reload() }
        .task { await watchForChanges() }
        .onChange(of: area) { _, _ in readCurrent() }
        // The Up next column is read again with each load, so a burst of
        // saves reads it once, after the store's pause.
        .onChange(of: store.loadedAt) { _, _ in readCurrent() }
        .sheet(item: $detailTarget) { target in
            StudentSequenceDetailSheet(target: target) { detailTarget = nil }
                #if os(macOS)
                .frame(minWidth: 720, minHeight: 640)
                .presentationSizingFitted()
                #else
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                #endif
        }
    }

    private func reload() async {
        await store.load(from: viewContext)
    }

    private func readCurrent() {
        current = ClassGridStrandPicks.current(area: area, in: viewContext)
    }

    /// Any context's save (a sync import included) of something the grid
    /// shows reloads it, a burst of saves once, as Three Years did.
    private func watchForChanges() async {
        let saves = NotificationCenter.default
            .notifications(named: NSManagedObjectContext.didSaveObjectIDsNotification)
            .map { Self.touched(in: $0) }
        for await touched in saves where !touched.isEmpty {
            store.scheduleReload(from: viewContext)
        }
    }

    /// The `reloadEntityNames` a did-save notification touched, read off
    /// object ids so it is safe on the posting thread.
    nonisolated static func touched(in notification: Notification) -> Set<String> {
        var names = Set<String>()
        for key in [NSInsertedObjectIDsKey, NSUpdatedObjectIDsKey, NSDeletedObjectIDsKey] {
            guard let ids = notification.userInfo?[key] as? Set<NSManagedObjectID> else { continue }
            for id in ids {
                if let name = id.entity.name, reloadEntityNames.contains(name) { names.insert(name) }
            }
        }
        return names
    }

    static func name(_ student: CurriculumStudentRef) -> String {
        StudentFormatter.displayName(firstName: student.firstName, lastName: student.lastName)
    }

    // MARK: - Cells

    private func cellMenu(
        row: ClassGridEngine.StrandGridRow, index: Int, grid: ClassGridEngine.StrandGrid
    ) -> some View {
        let column = grid.columns[index]
        let cell = row.cells[index]
        let name = Self.name(row.student)
        return Menu {
            if row.upNext != nil, !cell.isCurrent, !ClassGridStrandPicks.subjects(forArea: grid.area).isEmpty {
                Button("Make \(column.title) \(name)'s Up Next Strand", systemImage: "arrow.right.circle") {
                    pick(column, for: row.student)
                }
            }
            if let next = cell.next {
                Button("Open \(next.name)", systemImage: "book") { appRouter.navigateToLesson(next.id) }
            }
            Button("Work, Presentations and Notes…", systemImage: "tray.full") {
                detailTarget = StudentSequenceDetailTarget(
                    studentID: row.student.id, studentName: name, area: grid.area,
                    sequence: column.name, lessonIDs: column.lessons.map(\.id)
                )
            }
        } label: {
            ClassGridStrandPill(cell: cell)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(Self.help(cell, column: column, name: name))
        .accessibilityLabel(Self.help(cell, column: column, name: name))
    }

    @ViewBuilder
    private func upNextCell(_ row: ClassGridEngine.StrandGridRow, grid: ClassGridEngine.StrandGrid) -> some View {
        switch row.upNext {
        case .pick?:
            Menu {
                ForEach(grid.columns.indices, id: \.self) { index in
                    let column = grid.columns[index]
                    if row.cells[index].progress != .done {
                        Button(column.title) { pick(column, for: row.student) }
                    }
                }
            } label: {
                ClassGridStrandUpNextLabel(upNext: row.upNext)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Choose \(Self.name(row.student))'s strand in \(grid.area)")
        default:
            ClassGridStrandUpNextLabel(upNext: row.upNext)
        }
    }

    private func pick(_ column: ClassGridEngine.StrandColumn, for student: CurriculumStudentRef) {
        guard !column.name.isEmpty, let message = ClassGridStrandPicks.pick(
            strand: column.name, area: area, for: student.id, name: Self.name(student), in: viewContext
        ) else { return }
        readCurrent()
        ToastService.shared.show(message, type: .info, duration: 3)
    }

    static func help(
        _ cell: ClassGridEngine.StrandCell, column: ClassGridEngine.StrandColumn, name: String
    ) -> String {
        var parts = ["\(name), \(column.title): \(cell.had) of \(cell.total) lessons had"]
        if cell.isCurrent { parts.append("her Up next strand") }
        if let next = cell.next { parts.append("next \(next.name)") }
        return parts.joined(separator: " · ")
    }
}
