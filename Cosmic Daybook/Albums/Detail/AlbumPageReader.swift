// AlbumPageReader.swift
// A lesson's Original album tab (plan "Lessons view A + Albums fold"): the
// album PDF opened at the lesson's page, with ‹ › and "p. N" to keep reading
// past the lesson, an optional strip of page thumbnails, and, on the iPad,
// Pencil markup over the pages. It took the place of the Albums section's
// reader (`AlbumDetailView`, removed), so it also does the work that reader
// did when it showed: it opens the album library, remaps marks after an
// album is renamed (`repairAlbumIdentities`), picks up albums changed
// outside the app, saves each page's ink 800 ms after its last stroke and
// the reading position 1.5 s after the last page turn, flushing both when it
// goes away or the app leaves the foreground.
//
// The controls sit in the pages bar, never in the window toolbar: a
// toolbar item that resizes with the page number took the Mac window down
// (2026-09-10).

import CoreData
import PDFKit
import SwiftUI
#if os(iOS)
import PencilKit
#endif

struct AlbumPageReader<Leading: View>: View {
    let start: AlbumPanelPage
    /// Said beside the page number, as "Not a lesson in your library".
    var note: String?
    /// What sits first in the bar: the lesson's Remade pages | Original
    /// album switch.
    @ViewBuilder var leading: () -> Leading

    @Environment(AlbumLibrary.self) private var library
    @Environment(\.managedObjectContext) private var context
    @Environment(\.scenePhase) private var scenePhase

    @State private var currentPage: Int
    @State private var jump: AlbumPageJump?
    @State private var proxy = AlbumPDFViewerProxy()
    @State private var showThumbnails = false
    @State private var positionSaves = AlbumSaveDebouncer<String, ContinuousClock>(
        delay: AlbumReaderSaves.positionSaveDelay, clock: ContinuousClock())
    #if os(iOS)
    @State private var ink = InkController()
    /// Each page's ink saves 800 ms after that page's last change.
    @State private var inkSaves = AlbumSaveDebouncer<Int, ContinuousClock>(
        delay: AlbumReaderSaves.inkSaveDelay, clock: ContinuousClock())
    #endif

    init(start: AlbumPanelPage, note: String? = nil, @ViewBuilder leading: @escaping () -> Leading) {
        self.start = start
        self.note = note
        self.leading = leading
        _currentPage = State(initialValue: start.pageIndex)
    }

    private var album: Album? { library.album(id: start.albumID) }

    private var albumTitle: String {
        album?.title ?? Album.cleanTitle(from: URL(fileURLWithPath: start.albumID))
    }

    var body: some View {
        VStack(spacing: 0) {
            bar
            Divider()
            content
        }
        .task(id: start.id) {
            library.bootstrapIfNeeded()
            library.repairAlbumIdentities(in: context)
            currentPage = start.pageIndex
            jump = AlbumPageJump(id: UUID(), pageIndex: start.pageIndex)
        }
        // A renamed or moved PDF keeps the guide's ink and lesson links
        // (each load sets the flag; a reload may not change the state).
        .onChange(of: library.state) {
            library.repairAlbumIdentities(in: context)
            loadInk()
        }
        .onChange(of: library.needsIdentityRepair) { library.repairAlbumIdentities(in: context) }
        .onChange(of: currentPage) { schedulePositionSave() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                // Albums edited outside the app are picked up on coming back.
                library.refreshIfChanged()
            case .background:
                flushSaves()
            default:
                break
            }
        }
        .onAppear { loadInk() }
        .onDisappear { flushSaves() }
    }

    // MARK: - The bar

    private var bar: some View {
        HStack(spacing: 8) {
            leading()
            Spacer(minLength: 8)
            if let note {
                Text(note)
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Button("Previous Page", systemImage: "chevron.left") { step(-1) }
                .labelStyle(.iconOnly)
                .disabled(album == nil || currentPage <= 0)
            Text("p. \(currentPage + 1)")
                .font(AppTheme.ScaledFont.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 52)
                .accessibilityLabel("Page \(currentPage + 1) of \(albumTitle)")
            Button("Next Page", systemImage: "chevron.right") { step(1) }
                .labelStyle(.iconOnly)
                .disabled(album == nil || currentPage + 1 >= (album?.pageCount ?? 0))
            Toggle(isOn: $showThumbnails) {
                Label("Page Thumbnails", systemImage: "rectangle.grid.1x2")
            }
            .toggleStyle(.button)
            .labelStyle(.iconOnly)
            .help("Show page thumbnails")
            .disabled(album == nil)
            #if os(iOS)
            Toggle(isOn: markupBinding) {
                Label("Markup with Pencil", systemImage: "pencil.tip.crop.circle")
            }
            .toggleStyle(.button)
            .labelStyle(.iconOnly)
            .disabled(album == nil)
            #endif
        }
        .buttonStyle(.bordered)
        .frame(minHeight: 44)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
    }

    #if os(iOS)
    private var markupBinding: Binding<Bool> {
        Binding(get: { ink.markupEnabled }, set: { ink.markupEnabled = $0 })
    }
    #endif

    private func step(_ delta: Int) {
        guard let album else { return }
        let target = min(max(currentPage + delta, 0), album.pageCount - 1)
        jump = AlbumPageJump(id: UUID(), pageIndex: target)
        currentPage = target
    }

    // MARK: - The pages

    @ViewBuilder
    private var content: some View {
        if let document = album?.document {
            #if os(macOS)
            HStack(spacing: 0) {
                viewer(document)
                if showThumbnails {
                    Divider()
                    ThumbnailStripView(proxy: proxy).frame(width: 96)
                }
            }
            #else
            VStack(spacing: 0) {
                viewer(document)
                if showThumbnails {
                    Divider()
                    ThumbnailStripView(proxy: proxy).frame(height: 104)
                }
            }
            #endif
        } else {
            switch library.state {
            case .loading:
                ProgressView("Opening the albums…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .needsFolder:
                unavailable("No Albums Here Yet", "Choose your albums folder in Settings › Connections › Albums to read this page.")
            case .ready, .failed:
                unavailable(
                    "Album Not Found",
                    "This album isn't in your album folders on this device. It may have been moved or renamed."
                )
            }
        }
    }

    @ViewBuilder
    private func viewer(_ document: PDFDocument) -> some View {
        #if os(iOS)
        AlbumPDFViewer(document: document, currentPageIndex: $currentPage, jump: jump, proxy: proxy,
                       inkController: ink)
        #else
        AlbumPDFViewer(document: document, currentPageIndex: $currentPage, jump: jump, proxy: proxy)
        #endif
    }

    private func unavailable(_ title: String, _ message: String) -> some View {
        ContentUnavailableView(title, systemImage: "books.vertical", description: Text(message))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Saving

    private func schedulePositionSave() {
        let albumID = start.albumID
        let pageIndex = currentPage
        positionSaves.schedule(albumID) {
            AlbumUserDataStore.saveReadingPosition(albumID: albumID, pageIndex: pageIndex, in: context)
        }
    }

    private func flushSaves() {
        positionSaves.flush()
        #if os(iOS)
        inkSaves.flush()
        #endif
    }

    /// The album's saved drawings into the canvases, each change saved for its own page.
    private func loadInk() {
        #if os(iOS)
        let albumID = start.albumID
        var drawings: [Int: PKDrawing] = [:]
        for item in AlbumUserDataStore.ink(albumID: albumID, in: context) {
            if let data = item.drawingData, let drawing = try? PKDrawing(data: data) {
                drawings[Int(item.pageIndex)] = drawing
            }
        }
        ink.drawings = drawings
        ink.onSave = { pageIndex, drawing in
            // Per page: a drawing on one page never cancels another page's save.
            inkSaves.schedule(pageIndex) {
                AlbumReaderSaves.saveInk(drawing, albumID: albumID, pageIndex: pageIndex, in: context)
            }
        }
        #endif
    }
}

/// The reader's save timings and its ink write, kept off the generic view so
/// tests can reach them.
enum AlbumReaderSaves {
    /// How long page turns settle before the reading position is written.
    static let positionSaveDelay = Duration.milliseconds(1500)
    /// How long after a page's last stroke its ink is written.
    static let inkSaveDelay = Duration.milliseconds(800)

    #if os(iOS)
    /// Writes one page's drawing; an erased page drops its row.
    static func saveInk(_ drawing: PKDrawing, albumID: String, pageIndex: Int,
                        in context: NSManagedObjectContext) {
        let data = drawing.strokes.isEmpty ? Data() : drawing.dataRepresentation()
        AlbumUserDataStore.saveInk(albumID: albumID, pageIndex: pageIndex,
                                   drawingData: data, in: context)
    }
    #endif
}
