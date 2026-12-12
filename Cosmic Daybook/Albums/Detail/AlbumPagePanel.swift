// AlbumPagePanel.swift
// One album page beside the screen the guide is on (plan "Library
// essentials", Step 1): on Today, a lesson with an album link but no pages
// opens its album at that page here, beside the day. "Open in Lessons" goes
// to the lesson's Original album tab (plan "Lessons view A + Albums fold").
//
// The album library loads the first time an album is shown, so it is
// usually not open yet: the panel opens it (`bootstrapIfNeeded`, as an
// album tool does) and says so while it does.

import PDFKit
import SwiftUI

/// The album page a panel shows.
struct AlbumPanelPage: Identifiable, Equatable {
    var id: String { "\(albumID)|\(pageIndex)" }
    let albumID: String
    let pageIndex: Int
    /// The lesson's title on that page, when the link has one.
    var lessonTitle: String?

    init(albumID: String, pageIndex: Int, lessonTitle: String? = nil) {
        self.albumID = albumID
        self.pageIndex = pageIndex
        self.lessonTitle = lessonTitle
    }

    init?(lesson: CDLesson) {
        guard let link = lesson.albumLink else { return nil }
        self.init(albumID: link.albumID, pageIndex: link.pageIndex, lessonTitle: link.lessonTitle ?? lesson.name)
    }
}

struct AlbumPagePanel: View {
    let page: AlbumPanelPage
    /// Done; nil where the page is part of a screen rather than a panel
    /// beside it.
    let onClose: (() -> Void)?

    @Environment(AlbumLibrary.self) private var library
    @State private var currentPage: Int
    @State private var jump: AlbumPageJump?

    init(page: AlbumPanelPage, onClose: (() -> Void)?) {
        self.page = page
        self.onClose = onClose
        _currentPage = State(initialValue: page.pageIndex)
    }

    private var album: Album? { library.album(id: page.albumID) }

    private var albumTitle: String {
        album?.title ?? Album.cleanTitle(from: URL(fileURLWithPath: page.albumID))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .task(id: page.id) {
            library.bootstrapIfNeeded()
            currentPage = page.pageIndex
            jump = AlbumPageJump(id: UUID(), pageIndex: page.pageIndex)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(page.lessonTitle ?? albumTitle)
                    .font(AppTheme.ScaledFont.bodySemibold)
                    .lineLimit(2)
                Text("\(albumTitle) · page \(currentPage + 1)")
                    .font(AppTheme.ScaledFont.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button("Open in Lessons") {
                AppRouter.shared.navigateToAlbumPage(albumID: page.albumID, pageIndex: currentPage)
                onClose?()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Opens this page's lesson in Lessons, on its Original album tab")
            if let onClose {
                Button("Done", action: onClose)
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var content: some View {
        if let document = album?.document {
            AlbumPDFViewer(document: document, currentPageIndex: $currentPage, jump: jump, proxy: nil)
        } else {
            switch library.state {
            case .loading:
                ProgressView("Opening the albums…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .needsFolder:
                unavailable(
                    "No Albums Here Yet",
                    "Choose your albums folder in Settings › Connections › Albums to see this page here."
                )
            case .ready, .failed:
                unavailable(
                    "Album Not Found",
                    "This lesson's album isn't in your album folders on this device. "
                        + "It may have been moved or renamed."
                )
            }
        }
    }

    private func unavailable(_ title: String, _ message: String) -> some View {
        ContentUnavailableView(title, systemImage: "books.vertical", description: Text(message))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
