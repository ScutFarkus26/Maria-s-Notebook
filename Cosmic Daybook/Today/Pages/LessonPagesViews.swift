// LessonPagesViews.swift
// The pieces the side panel and the teaching view share (plan "Lesson pages
// beside Today"): one lesson as Today describes it, the pages themselves, and
// the Other files and Print buttons.

import CoreData
import PDFKit
import SwiftUI

/// One of Today's lessons, as the pages views show it. Built by Today on each
/// draw, so a Given or a reload shows at once.
struct LessonPagesItem {
    /// The presentation's id.
    let id: UUID
    let lessonName: String
    /// "9:00 AM · Geometry · Lines · 3 of 7"; nil when it has none of them.
    let placeLine: String?
    let children: [TodayStudentChips.Chip]
    let isRecorded: Bool
    let lesson: CDLesson?
    /// The lesson's pages, by the one rule (`LessonPlanDocument`).
    let pages: CDLessonAttachment?
    /// Its album page, for a lesson with no pages.
    let albumPage: AlbumPanelPage?

    var pagesArePDF: Bool { pages.map(LessonPlanDocument.isPDF) ?? false }
}

/// The pages, or what stands in their place: opening, not found, not a PDF,
/// or no pages yet. Opens the file when the pages change and closes it when
/// the view goes.
struct LessonPagesBody: View {
    let item: LessonPagesItem
    @Bindable var file: LessonPagesFile
    /// "Album page" on a lesson with no pages: shows it in place of them.
    var onShowAlbumPage: ((AlbumPanelPage) -> Void)?

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task(id: item.pages?.id) { await openPages() }
            .onDisappear { file.close() }
    }

    @ViewBuilder
    private var content: some View {
        if let pages = item.pages, !item.pagesArePDF {
            notAPDF(pages)
        } else if item.pages == nil {
            noPages
        } else {
            switch file.phase {
            case .idle, .loading:
                ProgressView("Opening the pages…")
            case .unavailable(let message):
                ContentUnavailableView(
                    "Pages Not Found", systemImage: "doc.questionmark", description: Text(message)
                )
            case .ready(let document):
                AlbumPDFViewer(document: document, currentPageIndex: $file.currentPage, jump: nil, proxy: nil)
                    // A new viewer per file, so the next lesson starts on its first page.
                    .id(file.openID)
            }
        }
    }

    private func notAPDF(_ pages: CDLessonAttachment) -> some View {
        ContentUnavailableView {
            Label("These Pages Open in Another App", systemImage: "doc.richtext")
        } description: {
            Text("\(pages.title) isn't a PDF, so it can't show here.")
        } actions: {
            Button("Open the Pages") { LessonPagesActions.openOutside(pages) }
                .buttonStyle(.borderedProminent)
        }
    }

    private var noPages: some View {
        ContentUnavailableView {
            Label("No Pages Yet", systemImage: "doc")
        } description: {
            Text("This lesson has no pages attached.")
        } actions: {
            if let page = item.albumPage, let onShowAlbumPage {
                Button {
                    onShowAlbumPage(page)
                } label: {
                    Label("Album Page", systemImage: "books.vertical")
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func openPages() async {
        guard let pages = item.pages, item.pagesArePDF, let id = pages.id else {
            file.close()
            return
        }
        let url = LessonPlanDocument.fileURL(of: pages)
        await file.open(url, id: id)
        if case .unavailable(let message) = file.phase, file.openID == id {
            ToastService.shared.showError(message)
        }
    }
}

/// Other files and Print, in the panel's header and the teaching view's top bar.
struct LessonPagesFileButtons: View {
    let item: LessonPagesItem
    let file: LessonPagesFile

    /// The lesson's other files, read once per lesson (a fetch).
    @State private var otherFiles: [CDLessonAttachment] = []

    var body: some View {
        HStack(spacing: 8) {
            if showsMenu {
                otherFilesMenu
            }
            Button {
                printPages()
            } label: {
                Label("Print", systemImage: "printer")
            }
            .disabled(file.document == nil)
            .help("Prints these pages")
        }
        .task(id: item.lesson?.objectID) {
            otherFiles = item.lesson.map { lesson in
                LessonFileStorage.getAttachments(forLesson: lesson, includeInherited: true)
                    .filter { $0.id != item.pages?.id }
            } ?? []
        }
    }

    private var showsMenu: Bool {
        #if os(macOS)
        return item.pages != nil || !otherFiles.isEmpty
        #else
        return !otherFiles.isEmpty
        #endif
    }

    private var otherFilesMenu: some View {
        Menu {
            #if os(macOS)
            if let pages = item.pages {
                Button("Open in Preview") { LessonPagesActions.openOutside(pages) }
                if !otherFiles.isEmpty { Divider() }
            }
            #endif
            ForEach(otherFiles, id: \.objectID) { attachment in
                Button {
                    LessonPagesActions.openOutside(attachment)
                } label: {
                    Label(attachment.title, systemImage: LessonPagesActions.icon(for: attachment))
                }
            }
        } label: {
            Label(otherFiles.isEmpty ? "Other Files" : "Other Files (\(otherFiles.count))", systemImage: "folder")
        }
        .help("Opens the lesson's other files")
    }

    private func printPages() {
        guard let document = file.document else { return }
        if !PDFPrinting.present(document, jobName: item.lessonName) {
            ToastService.shared.showError("Couldn't open the print window. Try again.")
        }
    }
}

enum LessonPagesActions {
    /// Opens a lesson file the old way: Quick Look or the share sheet on
    /// iPhone and iPad, its own app on the Mac.
    static func openOutside(_ attachment: CDLessonAttachment) {
        guard let url = LessonPlanDocument.fileURL(of: attachment) else {
            ToastService.shared.showError(LessonPagesFile.notFoundMessage)
            return
        }
        LessonPlanDocument.open(fileAt: url)
    }

    static func icon(for attachment: CDLessonAttachment) -> String {
        switch attachment.fileType.trimmed().lowercased() {
        case "pdf": return "doc.richtext"
        case "png", "jpg", "jpeg", "heic": return "photo"
        default: return "doc"
        }
    }
}
