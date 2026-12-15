// LessonPagesView.swift
// A lesson's pages, first on its page (plan "Lessons view A + Albums fold"):
// a Remade pages | Original album switch with the page count and Print on
// the same row, over the pages themselves, edge to edge. Remade pages are
// the lesson's pages by the one rule (`LessonPlanDocument`), drawn in place
// when they are a PDF; Original album is the album the lesson is linked to,
// opened at its page in `AlbumPageReader`, where the guide can keep reading
// past the lesson. Print sends the remade pages to the system's print UI
// (`PDFPrinting`). A lesson with no remade pages but an album link opens on
// Original album.
//
// The album library is opened only when the album is shown: it loads every
// album PDF the first time.
//
// `fillsScreen`, when the lesson's page passes it, puts a Fill Screen button
// beside the switch (`LessonPagesFill.swift`). Only the remade pages report
// scrolling to the page (`\.pagesScroll`); the album opens partway in, so it
// folds the header by hand only.

import CoreData
import PDFKit
import SwiftUI

struct LessonPagesView: View {
    let lesson: CDLesson

    enum Kind: String, CaseIterable, Identifiable {
        case remade, album
        var id: String { rawValue }
        var title: String { self == .remade ? "Remade pages" : "Original album" }
    }

    /// What the remade pages are, once looked up.
    enum Remade {
        case loading
        case none
        /// A PDF, drawn here.
        case document(PDFDocument)
        /// A file that isn't a PDF (a Pages file): opened outside.
        case otherFile
        /// The file couldn't be read (moved, or still downloading).
        case unreadable
    }

    @State private var kind: Kind?
    @State private var remade: Remade
    @State private var pageIndex = 0
    @State private var printMessage: String?

    /// Where Show in Album or a search result asked the album to open; the
    /// pages start on Original album there.
    let albumStart: AlbumPanelPage?

    /// The page's header folded so the pages fill the screen (nil: no button).
    var fillsScreen: Binding<Bool>?

    /// `remade` starts the look-up somewhere other than loading (a picture of the page).
    init(lesson: CDLesson, remade: Remade = .loading, albumStart: AlbumPanelPage? = nil,
         fillsScreen: Binding<Bool>? = nil) {
        self.lesson = lesson
        self.albumStart = albumStart
        self.fillsScreen = fillsScreen
        _remade = State(initialValue: remade)
        _kind = State(initialValue: albumStart != nil ? .album : nil)
    }

    private var shownKind: Kind {
        if let kind { return kind }
        if case .none = remade, lesson.albumLink != nil { return .album }
        return .remade
    }

    /// The album page Original album opens at.
    private var albumPage: AlbumPanelPage? {
        albumStart ?? AlbumPanelPage(lesson: lesson)
    }

    var body: some View {
        Group {
            if shownKind == .album, let albumPage {
                AlbumPageReader(start: albumPage) {
                    kindPicker
                    fillButton
                }
                .id(albumPage.id)
                .environment(\.pagesScroll, nil)
            } else {
                VStack(spacing: 0) {
                    remadeBar
                    Divider()
                    pages
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .task(id: lesson.objectID) { await loadRemade() }
        .onChange(of: albumStart) { _, start in if start != nil { kind = .album } }
        .alert("Couldn't Print", isPresented: Binding(
            get: { printMessage != nil }, set: { if !$0 { printMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(printMessage ?? "")
        }
    }

    private var kindPicker: some View {
        Picker("Which pages", selection: Binding(get: { shownKind }, set: { kind = $0 })) {
            ForEach(Kind.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }

    @ViewBuilder
    private var fillButton: some View {
        if let fillsScreen { PagesFillButton(fills: fillsScreen) }
    }

    private var remadeBar: some View {
        HStack(spacing: 8) {
            kindPicker
            fillButton
            Spacer(minLength: 8)
            switch remade {
            case .none:
                Text("No remade pages yet")
                    .font(AppTheme.ScaledFont.caption)
                    .fontWeight(.medium)
                    .foregroundStyle(.orange)
            case .document(let document):
                Text(document.pageCount == 1 ? "1 page" : "\(document.pageCount) pages")
                    .font(AppTheme.ScaledFont.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Button("Print", systemImage: "printer") { printPages(document) }
                    .buttonStyle(.bordered)
                    .help("Print this lesson's pages")
            default:
                EmptyView()
            }
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var pages: some View {
        switch shownKind {
        case .album:
            ContentUnavailableView(
                "No Album Page", systemImage: "books.vertical",
                description: Text("This lesson isn't linked to a page of its album. Claude can link it.")
            )
        case .remade:
            remadePages
        }
    }

    @ViewBuilder
    private var remadePages: some View {
        switch remade {
        case .loading:
            ProgressView()
        case .none:
            ContentUnavailableView(
                "No Remade Pages Yet", systemImage: "doc.badge.ellipsis",
                description: Text(lesson.albumLink == nil
                    ? "Attach the lesson's pages in Files below."
                    : "Switch to Original album to read it in the album.")
            )
        case .document(let document):
            AlbumPDFViewer(document: document, currentPageIndex: $pageIndex, jump: nil, proxy: nil)
        case .otherFile:
            ContentUnavailableView {
                Label("Pages Open Outside", systemImage: "doc.richtext")
            } description: {
                Text("This lesson's pages aren't a PDF, so they open in their own app.")
            } actions: {
                Button("Open Pages") { LessonPlanDocument.open(for: lesson) }
            }
        case .unreadable:
            ContentUnavailableView {
                Label("Couldn't Open the Pages", systemImage: "exclamationmark.triangle")
            } description: {
                Text("The file may have been moved, or may still be downloading from iCloud. Try again in a moment.")
            } actions: {
                Button("Try Again") { Task { await loadRemade() } }
            }
        }
    }

    private func loadRemade() async {
        remade = .loading
        pageIndex = 0
        guard let attachment = LessonPlanDocument.attachment(for: lesson) else {
            remade = .none
            return
        }
        guard LessonPlanDocument.isPDF(attachment) else {
            remade = .otherFile
            return
        }
        guard let url = LessonPlanDocument.fileURL(of: attachment),
              let document = await PDFPrinting.loadDocument(at: url) else {
            remade = .unreadable
            return
        }
        remade = .document(document)
    }

    private func printPages(_ document: PDFDocument) {
        if !PDFPrinting.present(document, jobName: lesson.name) {
            printMessage = "Couldn't open the print window. Try again."
        }
    }
}
