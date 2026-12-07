import Foundation
import PDFKit
import SwiftUI
import Testing
#if os(iOS)
import UIKit
#endif
@testable import CosmicDaybook

/// Pictures of the reworked Given sheet (one child on Follow-up, so the
/// "What to do" line shows) and the work chart, drawn from the real views
/// hosted in a window and snapshotted: their segmented controls and text
/// field are UIKit underneath, which `ImageRenderer` draws as a placeholder.
/// The chart's grid is drawn without its scroll view. With `PICTURES_DIR`
/// set (pass `TEST_RUNNER_PICTURES_DIR=<folder>` in the environment of
/// `xcodebuild test-without-building`) they are saved there as
/// "Given sheet follow-up (light).png" and so on; the repo keeps them in
/// `docs/Pictures/`. Sample names, not the class's.
@Suite("Given sheet and work chart pictures")
@MainActor
struct GivenAndWorkChartPictureTests {

    private static var folder: URL? {
        ProcessInfo.processInfo.environment["PICTURES_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    @Test("Picture: the Given sheet with one child on Follow-up")
    func givenSheet() async throws {
        let children = [("A", "Maya S"), ("B", "Theo L"), ("C", "Ora K")].map {
            UpNextRecordChild(id: $0.0, name: $0.1, checkFirst: nil, isAbsent: false)
        }
        var answers = GivenAnswers(children)
        answers.setFollowUp(true, for: "A")
        answers.setPractice(true, for: "B")
        answers.mastered.insert("B")
        answers.outcomes["C"] = .notReady
        answers.followUpTitle = "Draw three kinds of lines in her notebook"
        #expect(answers.anyoneFollowUp(children))

        // The sheet's own sections, in a form, as `GivenSheet` lays them out.
        let sheet = NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Kinds of Lines").font(.headline)
                        Text("Geometry · Lines · 2 of 7").font(.caption).foregroundStyle(.secondary)
                    }
                    LabeledContent("Day", value: "Today")
                }
                Section { GivenEveryoneRow(children: children, answers: .constant(answers)) }
                Section {
                    ForEach(children) { child in GivenChildRow(child: child, answers: .constant(answers)) }
                }
                Section {
                    GivenFollowUpField(title: .constant(answers.followUpTitle))
                } header: {
                    Text("Follow-up work")
                } footer: {
                    Text("One follow-up work item for each child with Follow-up, with no due date. "
                         + "Left blank, it's called \u{201C}Follow up: Kinds of Lines\u{201D}.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Given")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
        try await saveHosted(sheet, named: "Given sheet follow-up", size: CGSize(width: 393, height: 1_260))
    }

    /// Draws `view` in a window of `size` in both schemes and, when the run
    /// asked for pictures, saves "<name> (light).png" and "<name> (dark).png".
    private func saveHosted(_ view: some View, named name: String, size: CGSize) async throws {
        for scheme in [ColorScheme.light, .dark] {
            let png = try await Self.hostedPNG(view, scheme: scheme, size: size)
            #expect((png?.count ?? 0) > 1_000)
            if let folder = Self.folder, let png {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let file = "\(name) (\(scheme == .dark ? "dark" : "light")).png"
                try png.write(to: folder.appendingPathComponent(file))
            }
        }
    }

    /// `view` drawn in a real window, so the segmented controls and the text
    /// field (UIKit underneath, which `ImageRenderer` leaves as a placeholder)
    /// draw as they do on screen.
    private static func hostedPNG(_ view: some View, scheme: ColorScheme, size: CGSize) async throws -> Data? {
        #if os(iOS)
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        )
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.overrideUserInterfaceStyle = scheme == .dark ? .dark : .light
        let host = UIHostingController(rootView: view.environment(\.colorScheme, scheme))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(600))
        host.view.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            _ = window.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: true)
        }
        return image.pngData()
        #else
        return nil
        #endif
    }

    @Test("Picture: the work chart")
    func workChart() async throws {
        let maya = WorkChart.Child(id: UUID(), name: "Maya S", level: .upper)
        let theo = WorkChart.Child(id: UUID(), name: "Theo L", level: .adolescent)
        let ora = WorkChart.Child(id: UUID(), name: "Ora K", level: .upper)
        let dina = WorkChart.Child(id: UUID(), name: "Dina R", level: .upper)
        func work(
            _ child: WorkChart.Child, _ kind: WorkKind, _ area: String, _ lesson: String,
            title: String = "", age: Int
        ) -> WorkChart.Work {
            WorkChart.Work(
                id: UUID(), studentID: child.id.uuidString, kind: kind, isSharedRow: false,
                libraryArea: area, lessonName: lesson, title: title, ageDays: age, canMaster: true
            )
        }
        let works = [
            work(maya, .practiceLesson, "Math", "Checkerboard", age: 12),
            work(maya, .followUpAssignment, "Geometry", "Kinds of Lines", title: "Draw three kinds of lines", age: 2),
            work(maya, .practiceLesson, "Language", "Sentence Analysis", age: 5),
            work(theo, .followUpAssignment, "History", "Timeline of Life", title: "Finish the timeline", age: 8),
            work(theo, .practiceLesson, "Art", "Color Wheel", age: 1),
            work(ora, .practiceLesson, "Biology", "Parts of the Leaf", age: 3),
            work(ora, .practiceLesson, "Math", "Long Division", age: 0)
        ]
        let rows = WorkChart.rows(children: [maya, theo, ora, dina], works: works, level: .all)
        #expect(rows.count == 4)
        let width: CGFloat = 900
        let view = VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("Level", selection: .constant(WorkChart.LevelFilter.all)) {
                    ForEach(WorkChart.LevelFilter.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
                WorkChartKey()
                // The real bar's Print and Share, drawn as their icons.
                Button {} label: { Label("Print", systemImage: "printer") }
                Button {} label: { Label("Share", systemImage: "square.and.arrow.up") }
            }
            .labelStyle(.iconOnly)
            WorkChartGrid(rows: rows, cellWidth: WorkChartGrid.cellWidth(fitting: width - 32))
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.background)
        try await saveHosted(view, named: "Work chart", size: CGSize(width: width, height: 560))
    }

    @Test("The printed chart is a PDF with a page per ten children")
    func printedPages() throws {
        let children = (0..<12).map { WorkChart.Child(id: UUID(), name: "Child \($0)", level: .upper) }
        let rows = WorkChart.rows(children: children, works: [], level: .all)
        let document = try #require(WorkChartPrinting.document(rows: rows, level: .upper))
        #expect(document.pageCount == 2)
        #expect(WorkChartPrinting.title(level: .upper, page: 1, of: 2) == "Work chart · Upper · page 1 of 2")
        #expect(WorkChartPrinting.title(level: .all, page: 1, of: 1) == "Work chart")
    }
}
