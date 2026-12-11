// UpNextDaySheet.swift
// Print Day Sheet on the Up next page (plan "Up next running list", step
// 4): one page for today, morning and afternoon, each lesson at its time
// with its children and the earlier work to check, the class's blocks and
// the children's groups in gray, then "If there's time" with the next two.

import PDFKit
import SwiftUI

struct UpNextDaySheetPage: View {
    let list: UpNextRunningList
    let today: Date

    private struct Line: Identifiable {
        let id: String
        let start: Int
        let time: String
        let title: String
        let detail: String
        let isBlock: Bool
    }

    private var lines: [Line] {
        guard let day = list.days.first else { return [] }
        let lessons = list.rows(onDay: 0).map {
            Line(id: $0.id, start: $0.timed.start, time: UpNextRunningWords.time($0.timed.start),
                 title: $0.lessonName, detail: $0.childNames, isBlock: false)
        }
        var seen = Set<String>()
        let blocks = (day.classBlocks + day.childrenBusy).filter { seen.insert("\($0.title)|\($0.start)").inserted }
            .map {
                Line(id: "block|\($0.title)|\($0.start)", start: $0.start,
                     time: "\(UpNextRunningWords.time($0.start))–\(UpNextRunningWords.time($0.end))",
                     title: $0.title,
                     detail: $0.children.map { list.names[$0] ?? "" }.sorted().joined(separator: ", "),
                     isBlock: true)
            }
        return (lessons + blocks).sorted { $0.start < $1.start }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Day sheet · \((list.days.first?.day ?? today).formatted(date: .complete, time: .omitted))")
                .font(.title2.bold())
            half("Morning", lines.filter { $0.start < 12 * 60 })
            half("Afternoon", lines.filter { $0.start >= 12 * 60 })
            if !list.extras.isEmpty {
                Text("If there's time").font(.headline)
                ForEach(list.extras) { row in
                    Text("☐ \(row.lessonName) — \(row.childNames)")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(36)
        .frame(width: 612, alignment: .topLeading)
        .environment(\.colorScheme, .light)
    }

    private func half(_ title: String, _ lines: [Line]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            if lines.isEmpty { Text("Nothing planned").foregroundStyle(.secondary) }
            ForEach(lines) { line in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(line.time).monospacedDigit().frame(width: 90, alignment: .leading)
                    Text(line.isBlock ? line.title : "☐ \(line.title)").bold(!line.isBlock)
                    Text(line.detail).foregroundStyle(.secondary)
                }
                .foregroundStyle(line.isBlock ? .secondary : .primary)
            }
        }
    }
}

enum UpNextDaySheet {

    /// The sheet as a one-page letter PDF, or nil when it couldn't be drawn.
    @MainActor
    static func document(list: UpNextRunningList, today: Date) -> PDFDocument? {
        let pageSize = CGSize(width: 612, height: 792)
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: pageSize)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let pdf = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        let renderer = ImageRenderer(content: UpNextDaySheetPage(list: list, today: today))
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
        pdf.closePDF()
        return PDFDocument(data: data as Data)
    }
}
