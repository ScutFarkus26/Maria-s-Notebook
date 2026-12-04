// ClassGridStrandsTable.swift
// The By strand grid's drawing (mockup board 3): a header of strand names
// with their lesson counts, a row per child, and the Up next column; the
// pills and the key. Plain views over `ClassGridEngine.StrandGrid`, so a
// picture draws the same grid the screen shows.

import SwiftUI

/// The grid itself. `cell` draws one child's cell in one strand (the
/// screen's menu, or the plain pill); `upNext` her Up next column.
struct ClassGridStrandsTable<Cell: View, UpNext: View>: View {
    let grid: ClassGridEngine.StrandGrid
    let name: (CurriculumStudentRef) -> String
    @ViewBuilder let cell: (ClassGridEngine.StrandGridRow, Int) -> Cell
    @ViewBuilder let upNext: (ClassGridEngine.StrandGridRow) -> UpNext

    static var nameWidth: CGFloat { 140 }
    static var cellWidth: CGFloat { 92 }
    static var upNextWidth: CGFloat { 170 }

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                header("Child", width: Self.nameWidth)
                ForEach(grid.columns) { column in
                    header("\(column.title) · \(column.lessons.count)", width: Self.cellWidth)
                }
                header("Up next", width: Self.upNextWidth)
            }
            ForEach(grid.rows) { row in
                Divider().gridCellUnsizedAxes(.horizontal)
                GridRow {
                    Text(name(row.student))
                        .fontWeight(.medium)
                        .lineLimit(1)
                        .frame(width: Self.nameWidth, alignment: .leading)
                    ForEach(grid.columns.indices, id: \.self) { index in
                        cell(row, index)
                            .frame(width: Self.cellWidth, alignment: .leading)
                    }
                    upNext(row)
                        .frame(width: Self.upNextWidth, alignment: .leading)
                }
                .padding(.vertical, 5)
            }
        }
    }

    private func header(_ title: String, width: CGFloat) -> some View {
        Text(title)
            .font(AppTheme.ScaledFont.caption)
            .fontWeight(.semibold)
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
            .frame(width: width - 6, alignment: .bottomLeading)
            .frame(width: width, alignment: .leading)
            .padding(.bottom, 8)
    }
}

/// One cell: the current strand filled in, a finished one light blue, one
/// started grey, one not started a dash.
struct ClassGridStrandPill: View {
    let cell: ClassGridEngine.StrandCell

    var body: some View {
        Text(cell.label)
            .font(AppTheme.ScaledFont.caption)
            .fontWeight(cell.isCurrent ? .semibold : .regular)
            .monospacedDigit()
            .foregroundStyle(foreground)
            .padding(.horizontal, cell.progress == .notStarted && !cell.isCurrent ? 2 : 8)
            .padding(.vertical, 4)
            .background(background, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
    }

    private var foreground: Color {
        if cell.isCurrent { return .white }
        switch cell.progress {
        case .done: return .accentColor
        case .started: return .secondary
        case .notStarted: return Color.secondary.opacity(0.6)
        }
    }

    private var background: Color {
        if cell.isCurrent { return .accentColor }
        switch cell.progress {
        case .done: return Color.accentColor.opacity(0.15)
        case .started: return Color.primary.opacity(0.06)
        case .notStarted: return .clear
        }
    }
}

/// The Up next column: her next lesson in her current strand, or "Pick a
/// strand" in orange.
struct ClassGridStrandUpNextLabel: View {
    let upNext: ClassGridEngine.StrandUpNext?

    var body: some View {
        switch upNext {
        case .strand(_, let next)?:
            Text(next ?? "Strand finished")
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(next == nil ? .secondary : .primary)
                .lineLimit(2)
        case .pick?:
            Text("Pick a strand")
                .font(AppTheme.ScaledFont.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.orange)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
        case .elsewhere?:
            Text("In another album")
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(.secondary)
        case nil:
            Text("")
        }
    }
}

/// The key under the grid, scrolling sideways when the window is narrow.
struct ClassGridStrandsLegend: View {
    var body: some View {
        ScrollView(.horizontal) {
            ClassGridStrandsKey()
        }
        .scrollIndicators(.hidden)
        .background(.bar)
    }
}

/// The key's samples in a row (a picture draws this; it can't draw a
/// scroll view).
struct ClassGridStrandsKey: View {
    private static let samples: [(ClassGridEngine.StrandCell, String)] = [
        (.init(had: 2, total: 12, next: nil, isCurrent: true), "current strand, lessons had"),
        (.init(had: 3, total: 3, next: nil, isCurrent: false), "strand finished"),
        (.init(had: 1, total: 8, next: nil, isCurrent: false), "started, not current"),
        (.init(had: 0, total: 8, next: nil, isCurrent: false), "not started")
    ]

    var body: some View {
        HStack(spacing: 16) {
            ForEach(Self.samples.indices, id: \.self) { index in
                HStack(spacing: 6) {
                    ClassGridStrandPill(cell: Self.samples[index].0)
                    Text(Self.samples[index].1).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 6) {
                ClassGridStrandUpNextLabel(upNext: .pick)
                Text("no current strand: choose one").foregroundStyle(.secondary)
            }
        }
        .font(AppTheme.ScaledFont.caption)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
