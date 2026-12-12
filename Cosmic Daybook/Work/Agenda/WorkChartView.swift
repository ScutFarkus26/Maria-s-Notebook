// WorkChartView.swift
// Lessons & Work › Work › Chart: every enrolled child on one page, her open
// practice and follow-up by area and how old her oldest item is (the rules
// are `WorkChart`). Tap an item for Still going, Done or Mastered, the
// answers Today's "Look first" gives (`LessonRecorder.settle`). Print and
// Share make the chart a page (`WorkChartPrinting`).

import CoreData
import SwiftUI

struct WorkChartView: View {
    /// Every open work row, as the workspace fetched it.
    let works: [CDWorkModel]
    let lessonsByID: [UUID: CDLesson]
    /// The enrolled roster, in its order.
    let students: [CDStudent]
    let searchText: String

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dependencies) private var dependencies
    @SceneStorage("LessonsAndWork.chartLevel")
    private var levelRaw: String = WorkChart.LevelFilter.all.rawValue
    @State private var answering: WorkChart.Item?

    private var level: WorkChart.LevelFilter {
        WorkChart.LevelFilter(rawValue: levelRaw) ?? .all
    }

    var body: some View {
        let rows = chartRows
        VStack(spacing: 0) {
            bar(rows)
            Divider()
            if rows.isEmpty {
                ContentUnavailableView(
                    searchText.trimmed().isEmpty ? "No Children" : "No Matching Children",
                    systemImage: "tablecells",
                    description: Text(emptyLine)
                )
            } else {
                GeometryReader { proxy in
                    ScrollView([.horizontal, .vertical]) {
                        WorkChartGrid(
                            rows: rows,
                            cellWidth: WorkChartGrid.cellWidth(fitting: proxy.size.width - 32)
                        ) { answering = $0 }
                        .padding(16)
                    }
                }
            }
        }
        .confirmationDialog(
            answering?.title ?? "Work",
            isPresented: Binding(get: { answering != nil }, set: { if !$0 { answering = nil } }),
            titleVisibility: .visible,
            presenting: answering
        ) { item in
            Button(PracticeAnswer.stillGoing.title) { answer(item, .stillGoing) }
            Button("Done") { answer(item, .done) }
            if item.canMaster { Button("Mastered") { answer(item, .mastered) } }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text("\(item.kind.title), open \(WorkChart.ageLine(item.ageDays).lowercased()).")
        }
    }

    // MARK: - The bar

    /// One line when it fits; on an iPhone the key drops under the picker.
    private func bar(_ rows: [WorkChart.Row]) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                levelPicker
                Spacer(minLength: 8)
                WorkChartKey()
                pageButtons(rows)
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    levelPicker
                    Spacer(minLength: 8)
                    pageButtons(rows)
                }
                WorkChartKey()
            }
        }
        .labelStyle(.iconOnly)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var levelPicker: some View {
        Picker("Level", selection: Binding(get: { level }, set: { levelRaw = $0.rawValue })) {
            ForEach(WorkChart.LevelFilter.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }

    @ViewBuilder
    private func pageButtons(_ rows: [WorkChart.Row]) -> some View {
        Button {
            printChart(rows)
        } label: {
            Label("Print", systemImage: "printer")
        }
        .disabled(rows.isEmpty)
        ShareLink(
            item: WorkChartPage(rows: rows, level: level),
            preview: SharePreview("Work chart")
        ) {
            Label("Share", systemImage: "square.and.arrow.up")
        }
        .disabled(rows.isEmpty)
    }

    private var emptyLine: String {
        if !searchText.trimmed().isEmpty { return "No child's name matches this search." }
        switch level {
        case .all: return "Children enrolled in the class show here, with their open work."
        case .upper: return "No Upper Elementary children are enrolled."
        case .adolescent: return "No Adolescent children are enrolled."
        }
    }

    // MARK: - Rows

    private var workByID: [UUID: CDWorkModel] {
        Dictionary(works.compactMap { work in work.id.map { ($0, work) } }, uniquingKeysWith: { first, _ in first })
    }

    private var chartRows: [WorkChart.Row] {
        let today = AppCalendar.startOfDay(Date())
        let children = students.compactMap { student -> WorkChart.Child? in
            guard let id = student.id else { return nil }
            return WorkChart.Child(id: id, name: student.shortName, level: student.level)
        }
        let rows = works.compactMap { work -> WorkChart.Work? in
            guard let id = work.id, !work.isDeleted, work.status.isOpen else { return nil }
            let lesson = UUID(uuidString: work.lessonID).flatMap { lessonsByID[$0] }
            return WorkChart.Work(
                id: id, studentID: work.studentID, kind: work.displayKind, isSharedRow: work.isSharedRow,
                libraryArea: lesson?.area, lessonName: lesson?.name, title: work.title,
                ageDays: OpenWorkGrid.ageDays(for: work, today: today),
                canMaster: UUID(uuidString: work.lessonID) != nil && UUID(uuidString: work.studentID) != nil
            )
        }
        return WorkChart.rows(children: children, works: rows, level: level, search: searchText)
    }

    // MARK: - Actions

    private func answer(_ item: WorkChart.Item, _ answer: PracticeAnswer) {
        answering = nil
        guard let work = workByID[item.id], !work.isDeleted, work.status.isOpen else { return }
        do {
            try LessonRecorder.settle(
                [work.objectID: answer], context: viewContext, saveCoordinator: dependencies.saveCoordinator
            )
            let line = switch answer {
            case .stillGoing: "\(item.title): keep practicing."
            case .done: "\(item.title): done."
            case .setAside: "\(item.title): set aside."
            case .mastered: "\(item.title): mastered."
            }
            dependencies.toastService.showSuccess(line)
        } catch {
            dependencies.toastService.showError(PresentationFailureMessage.message(
                for: error, fallback: "Couldn't save that. Nothing was changed. Try again."
            ))
        }
    }

    private func printChart(_ rows: [WorkChart.Row]) {
        guard let document = WorkChartPrinting.document(rows: rows, level: level),
              PDFPrinting.present(document, jobName: "Work chart") else {
            dependencies.toastService.showError("Couldn't make the page to print. Try again.")
            return
        }
    }
}

// MARK: - The grid

/// The chart itself: drawn on screen and on the printed page.
struct WorkChartGrid: View {
    let rows: [WorkChart.Row]
    /// Each area column's width.
    var cellWidth: CGFloat = 160
    /// Called when an item is tapped; nil on the printed page.
    var onTap: ((WorkChart.Item) -> Void)?

    static let nameWidth: CGFloat = 110
    static let oldestWidth: CGFloat = 72
    static let spacing: CGFloat = 8

    /// The area columns' width when the chart fills `width`, never narrower
    /// than 140 points (the chart then scrolls sideways).
    static func cellWidth(fitting width: CGFloat) -> CGFloat {
        let areas = CGFloat(WorkChart.Area.allCases.count)
        let rest = width - nameWidth - oldestWidth - spacing * (areas + 1)
        return max(140, (rest / areas).rounded(.down))
    }

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: Self.spacing, verticalSpacing: 8) {
            GridRow {
                header("Child").frame(width: Self.nameWidth, alignment: .leading)
                ForEach(WorkChart.Area.allCases) { area in
                    header(area.title).frame(width: cellWidth, alignment: .leading)
                }
                header("Oldest").frame(width: Self.oldestWidth, alignment: .trailing)
            }
            Divider()
            ForEach(rows) { row in
                GridRow {
                    Text(row.name)
                        .font(.scaled(.subheadline, mac: 14, weight: .semibold))
                        .lineLimit(2)
                        .frame(width: Self.nameWidth, alignment: .leading)
                    if row.isEmpty {
                        Text("Nothing open")
                            .font(.scaled(.caption, mac: 12))
                            .foregroundStyle(.secondary)
                            .gridCellColumns(WorkChart.Area.allCases.count)
                    } else {
                        ForEach(WorkChart.Area.allCases) { area in
                            cell(row.items(in: area))
                        }
                    }
                    Text(row.oldestDays.map(WorkChart.ageLine) ?? "—")
                        .font(.scaled(.caption, mac: 12).monospacedDigit())
                        .foregroundStyle(row.oldestDays == nil ? HierarchicalShapeStyle.tertiary : .secondary)
                        .frame(width: Self.oldestWidth, alignment: .trailing)
                }
                Divider()
            }
        }
    }

    private func header(_ title: String) -> some View {
        Text(title)
            .font(.scaled(.caption, mac: 12, weight: .semibold))
            .foregroundStyle(.secondary)
    }

    private func cell(_ items: [WorkChart.Item]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(items) { item in
                if let onTap {
                    Button { onTap(item) } label: { WorkChartChip(item: item) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Keep practicing, done or mastered")
                } else {
                    WorkChartChip(item: item)
                }
            }
        }
        .frame(width: cellWidth, alignment: .leading)
    }
}

/// One open item: a symbol and a word say Practice or Follow-up, the color
/// says it again.
struct WorkChartChip: View {
    let item: WorkChart.Item

    static func tint(_ kind: WorkChart.Kind) -> Color {
        kind == .practice ? .blue : .orange
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(item.kind.title, systemImage: item.kind.systemImage)
                .font(.scaled(.caption2, mac: 12, weight: .semibold))
                .foregroundStyle(Self.tint(item.kind))
            Text(item.title)
                .font(.scaled(.caption, mac: 12))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        #if os(iOS)
        .frame(minHeight: 44)
        #endif
        .background(Self.tint(item.kind).opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
        .contentShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.kind.title): \(item.title)")
    }
}

/// What the chips mean.
struct WorkChartKey: View {
    var body: some View {
        HStack(spacing: 10) {
            ForEach([WorkChart.Kind.practice, .followUp], id: \.self) { kind in
                Label(kind.title, systemImage: kind.systemImage)
                    .labelStyle(.titleAndIcon)
                    .font(.scaled(.caption, mac: 12, weight: .semibold))
                    .foregroundStyle(WorkChartChip.tint(kind))
            }
        }
    }
}
