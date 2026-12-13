import CoreData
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
/// The chart is the real `WorkChartView` on an in-memory store, at an iPad
/// width and at an iPhone's, where its bar takes two lines. With `PICTURES_DIR`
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
            .navigationTitle("How did it go?")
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
            #if os(iOS)
            #expect((png?.count ?? 0) > 1_000)
            #endif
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

    @Test("Picture: the work chart, at iPad and iPhone widths")
    func workChart() async throws {
        let stack = try CoreDataTestHelpers.makeInMemoryStack()
        let context = stack.viewContext
        func child(_ first: String, _ last: String, _ level: CDStudent.Level) -> CDStudent {
            let student = CDStudent(context: context)
            student.id = UUID()
            student.firstName = first
            student.lastName = last
            student.level = level
            return student
        }
        let children = [
            child("Maya", "Stone", .upper), child("Theo", "Lane", .adolescent),
            child("Ora", "King", .upper), child("Dina", "Reed", .upper)
        ]
        var lessons: [UUID: CDLesson] = [:]
        var works: [CDWorkModel] = []
        func work(_ index: Int, _ kind: WorkKind, _ area: String, _ name: String, title: String = "", age: Int) {
            let lessonID = UUID()
            let lesson = CDLesson(context: context)
            lesson.id = lessonID
            lesson.name = name
            lesson.area = area
            lessons[lessonID] = lesson
            let item = CDWorkModel(context: context)
            item.id = UUID()
            item.studentID = children[index].id?.uuidString ?? ""
            item.lessonID = lessonID.uuidString
            item.kind = kind
            item.status = .active
            item.title = title
            item.createdAt = Calendar.current.date(byAdding: .day, value: -age, to: Date())
            works.append(item)
        }
        work(0, .practiceLesson, "Math", "Checkerboard", age: 12)
        work(0, .followUpAssignment, "Geometry", "Kinds of Lines", title: "Draw three kinds of lines", age: 2)
        work(0, .practiceLesson, "Language", "Sentence Analysis", age: 5)
        work(1, .followUpAssignment, "History", "Timeline of Life", title: "Finish the timeline", age: 8)
        work(1, .practiceLesson, "Art", "Color Wheel", age: 1)
        work(2, .practiceLesson, "Biology", "Parts of the Leaf", age: 3)
        work(2, .practiceLesson, "Math", "Long Division", age: 0)

        // The real view, bar and all, as Lessons & Work shows it.
        let chart = WorkChartView(works: works, lessonsByID: lessons, students: children, searchText: "")
            .environment(\.managedObjectContext, context)
            .background(.background)
        try await saveHosted(chart, named: "Work chart", size: CGSize(width: 900, height: 560))
        try await saveHosted(chart, named: "Work chart on iPhone", size: CGSize(width: 393, height: 700))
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
