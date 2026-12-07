// WorkChartPrinting.swift
// The work chart as pages, for Print and Share: landscape letter, the
// header and key on every page, drawn from the chart's own grid
// (`WorkChartGrid`) with `ImageRenderer`, the way the Parsha year map
// prints (`ParshaYearMapPrinting`). A page too tall for the sheet is
// scaled down to fit.

import CoreTransferable
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

enum WorkChartPrinting {
    static let pageSize = CGSize(width: 792, height: 612)
    static let rowsPerPage = 10
    private static let margin: CGFloat = 24

    /// The chart as a PDF document, or nil when it couldn't be drawn.
    static func document(rows: [WorkChart.Row], level: WorkChart.LevelFilter, on day: Date = Date()) -> PDFDocument? {
        data(rows: rows, level: level, on: day).flatMap(PDFDocument.init(data:))
    }

    /// The chart as PDF data, one page per `rowsPerPage` children.
    static func data(rows: [WorkChart.Row], level: WorkChart.LevelFilter, on day: Date = Date()) -> Data? {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: pageSize)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let pdf = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        let chunks = stride(from: 0, to: max(rows.count, 1), by: rowsPerPage).map {
            Array(rows[$0..<min($0 + rowsPerPage, rows.count)])
        }
        let width = pageSize.width - margin * 2
        for (index, chunk) in chunks.enumerated() {
            let page = VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title(level: level, page: index + 1, of: chunks.count)).font(.headline)
                    Spacer()
                    Text(day.formatted(date: .long, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                }
                WorkChartGrid(rows: chunk, cellWidth: WorkChartGrid.cellWidth(fitting: width))
                WorkChartKey()
            }
            .padding(margin)
            .frame(width: pageSize.width, alignment: .topLeading)
            .background(Color.white)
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
        return data as Data
    }

    /// "Work chart · Upper · page 1 of 2".
    static func title(level: WorkChart.LevelFilter, page: Int, of pages: Int) -> String {
        var parts = ["Work chart"]
        if level != .all { parts.append(level.title) }
        if pages > 1 { parts.append("page \(page) of \(pages)") }
        return parts.joined(separator: " · ")
    }
}

/// The chart as a PDF to share, drawn only when it is shared.
nonisolated struct WorkChartPage: Transferable {
    let rows: [WorkChart.Row]
    let level: WorkChart.LevelFilter

    struct DrawingFailed: Error {}

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .pdf) { page in
            let rows = page.rows
            let level = page.level
            guard let data = await MainActor.run(body: { WorkChartPrinting.data(rows: rows, level: level) }) else {
                throw DrawingFailed()
            }
            return data
        }
        .suggestedFileName("Work chart.pdf")
    }
}
