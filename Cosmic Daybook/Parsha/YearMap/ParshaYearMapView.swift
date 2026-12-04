// ParshaYearMapView.swift
// The Parsha year map (plan "Jewish school add-on", step 6; mockup board 6):
// weeks down, Danny's areas across, each cell the lessons linked to that
// week, with Given that week / Planned / Not planned in words as well as
// color; this week highlighted; Print. Reached from the This week sheet.

import CoreData
import PDFKit
import SwiftUI

struct ParshaYearMapView: View {
    var onOpen: ((CDLesson) -> Void)?

    @Environment(\.managedObjectContext) private var viewContext
    @State private var map: ParshaYearMap?
    @State private var printProblem: String?

    var body: some View {
        Group {
            if let map {
                ScrollViewReader { proxy in
                    ScrollView([.horizontal, .vertical]) {
                        ParshaYearMapGrid(map: map, onOpen: onOpen)
                            .padding()
                    }
                    .onAppear {
                        if let row = map.rows.first(where: \.isThisWeek) { proxy.scrollTo(row.id, anchor: .top) }
                    }
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Parsha year map")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Print", systemImage: "printer") { printMap() }
                    .disabled(map == nil)
            }
        }
        .safeAreaInset(edge: .bottom) { ParshaYearMapKey().padding(8).background(.bar) }
        .task { map = ParshaYearMap.load(in: viewContext) }
        .alert("Couldn't print", isPresented: showsPrintProblem) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(printProblem ?? "")
        }
    }

    private var showsPrintProblem: Binding<Bool> {
        Binding(get: { printProblem != nil }, set: { if !$0 { printProblem = nil } })
    }

    private func printMap() {
        guard let map, let document = ParshaYearMapPrinting.document(for: map),
              PDFPrinting.present(document, jobName: "Parsha year map") else {
            printProblem = "Couldn't open the print window. Try again."
            return
        }
    }
}

/// The grid itself: a plain view (no scroll view), so printing and pictures can draw it.
struct ParshaYearMapGrid: View {
    let map: ParshaYearMap
    var onOpen: ((CDLesson) -> Void)?

    static let weekColumnWidth: CGFloat = 170
    static let areaColumnWidth: CGFloat = 190

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 1, verticalSpacing: 1) {
            GridRow {
                Text("Week").frame(width: Self.weekColumnWidth, alignment: .leading)
                ForEach(map.areas, id: \.self) { area in
                    Text(area).frame(width: Self.areaColumnWidth, alignment: .leading)
                }
            }
            .font(AppTheme.ScaledFont.captionSmallSemibold)
            .foregroundStyle(.secondary)
            .padding(.vertical, 6)
            ForEach(map.rows) { row in
                GridRow {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.title)
                            .font(AppTheme.ScaledFont.bodySemibold)
                            .foregroundStyle(row.isChag ? Color.accentColor : .primary)
                        Text(row.isThisWeek ? "\(row.date) · this week" : row.date)
                            .font(AppTheme.ScaledFont.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: Self.weekColumnWidth, alignment: .leading)
                    ForEach(map.areas, id: \.self) { area in
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(row.cells[area] ?? []) { cell in
                                ParshaYearMapCellView(cell: cell, onOpen: onOpen)
                            }
                        }
                        .frame(width: Self.areaColumnWidth, alignment: .leading)
                    }
                }
                .padding(.vertical, 5)
                .background(row.isThisWeek ? Color.accentColor.opacity(0.08) : Color.clear)
                .overlay(alignment: .bottom) { Divider() }
                .id(row.id)
            }
        }
    }
}

/// One lesson in a cell: its name and its standing, in words and color.
struct ParshaYearMapCellView: View {
    let cell: ParshaYearMap.Cell
    var onOpen: ((CDLesson) -> Void)?

    var body: some View {
        let style = ParshaYearMapKey.style(for: cell.standing)
        let content = VStack(alignment: .leading, spacing: 1) {
            Text(cell.name).font(AppTheme.ScaledFont.caption).lineLimit(3)
            Text(cell.standing.label).font(AppTheme.ScaledFont.captionSmallSemibold)
        }
        .foregroundStyle(style.text)
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(style.fill, in: RoundedRectangle(cornerRadius: 6))
        if let onOpen {
            Button { onOpen(cell.lesson) } label: { content }
                .buttonStyle(.plain)
                .accessibilityLabel("\(cell.name), \(cell.standing.label)")
        } else {
            content
        }
    }
}

/// The key under the map, and the colors it names.
struct ParshaYearMapKey: View {
    struct Style {
        let fill: Color
        let text: Color
    }

    static func style(for standing: LinkStanding) -> Style {
        switch standing {
        case .given: return Style(fill: Color.green.opacity(0.18), text: Color(red: 0.08, green: 0.33, blue: 0.18))
        case .planned: return Style(fill: Color.accentColor.opacity(0.15), text: .primary)
        case .notPlanned: return Style(fill: Color.secondary.opacity(0.12), text: .primary)
        }
    }

    var body: some View {
        HStack(spacing: 16) {
            item(.given(day: .now, children: 1), "Given that week")
            item(.planned(day: nil, children: 1), "Planned")
            item(.notPlanned, "Linked, not planned")
            Text("This week is highlighted. Chagim are rows of their own.")
                .font(AppTheme.ScaledFont.caption).foregroundStyle(.secondary)
        }
        .font(AppTheme.ScaledFont.caption)
    }

    private func item(_ standing: LinkStanding, _ title: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3).fill(Self.style(for: standing).fill)
                .frame(width: 14, height: 14)
                .accessibilityHidden(true)
            Text(title)
        }
    }
}

/// The map as pages to print: landscape letter, the header on every page.
enum ParshaYearMapPrinting {
    static let pageSize = CGSize(width: 792, height: 612)
    static let rowsPerPage = 14

    @MainActor
    static func document(for map: ParshaYearMap) -> PDFDocument? {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: pageSize)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let pdf = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        let chunks = stride(from: 0, to: max(map.rows.count, 1), by: rowsPerPage).map {
            Array(map.rows[$0..<min($0 + rowsPerPage, map.rows.count)])
        }
        for (index, rows) in chunks.enumerated() {
            let page = VStack(alignment: .leading, spacing: 8) {
                Text("Parsha year map · page \(index + 1) of \(chunks.count)").font(.headline)
                ParshaYearMapGrid(map: ParshaYearMap(areas: map.areas, rows: rows))
                ParshaYearMapKey()
            }
            .padding(24)
            .environment(\.colorScheme, .light)
            let renderer = ImageRenderer(content: page)
            renderer.proposedSize = ProposedViewSize(width: pageSize.width, height: nil)
            pdf.beginPDFPage(nil)
            renderer.render { size, draw in
                let scale = min(1, pageSize.width / max(size.width, 1), pageSize.height / max(size.height, 1))
                pdf.saveGState()
                pdf.translateBy(x: 0, y: pageSize.height - size.height * scale)
                pdf.scaleBy(x: scale, y: scale)
                draw(pdf)
                pdf.restoreGState()
            }
            pdf.endPDFPage()
        }
        pdf.closePDF()
        return PDFDocument(data: data as Data)
    }
}
