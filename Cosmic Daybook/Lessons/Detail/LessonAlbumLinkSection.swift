// LessonAlbumLinkSection.swift
// The lesson side of the lesson ↔ album link: shows which album page this
// lesson is written up on, jumps to it, and removes the link.
//
// Shown only for a linked lesson. Claude sets links (`update_lesson`'s
// `album_id` / `album_page`); nothing guesses one since the album matcher
// was retired (plan "Library essentials", Step 4).

import CoreData
import SwiftUI

struct LessonAlbumLinkSection: View {
    @Environment(AlbumLibrary.self) private var library
    @Environment(\.appRouter) private var appRouter
    @Environment(\.managedObjectContext) private var context

    let lesson: CDLesson

    private var link: AlbumLink? { lesson.albumLink }

    /// The album a link points at, if the library happens to be loaded.
    /// It usually isn't: opening every album PDF is deliberately deferred
    /// until the guide visits the Albums section, so this row is built to
    /// read correctly from the stored link alone.
    private var linkedAlbum: Album? {
        link.flatMap { library.album(id: $0.albumID) }
    }

    /// Display name for the linked album, without needing it loaded.
    private var linkedAlbumTitle: String? {
        guard let link else { return nil }
        if let album = linkedAlbum { return album.title }
        return Album.cleanTitle(from: URL(fileURLWithPath: link.albumID))
    }

    var body: some View {
        if let link, let albumTitle = linkedAlbumTitle {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.verySmall) {
                HStack(spacing: AppTheme.Spacing.small + 2) {
                    Image(systemName: "books.vertical")
                        .foregroundStyle(.secondary)
                        .frame(width: 20)
                    Text("Album")
                        .font(AppTheme.ScaledFont.calloutSemibold)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    menu
                }
                linkRow(link, albumTitle: albumTitle)
            }
            .padding(.top, AppTheme.Spacing.verySmall)
        }
    }

    private func linkRow(_ link: AlbumLink, albumTitle: String) -> some View {
        Button {
            appRouter.navigateToAlbumPage(albumID: link.albumID, pageIndex: link.pageIndex)
        } label: {
            HStack(spacing: AppTheme.Spacing.small) {
                // Only rendered when the library is already open; the row
                // reads fine without it.
                if linkedAlbum != nil {
                    AlbumPageThumbnail(albumID: link.albumID,
                                       pageIndex: link.pageIndex, width: 38)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(link.lessonTitle ?? albumTitle)
                        .font(AppTheme.ScaledFont.body)
                        .multilineTextAlignment(.leading)
                    Text("\(albumTitle) · p. \(link.pageIndex + 1)")
                        .font(AppTheme.ScaledFont.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open this lesson in its album")
    }

    private var menu: some View {
        Menu {
            Button("Remove Link", role: .destructive) {
                LessonAlbumLinks.unlink(lesson, in: context)
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .accessibilityLabel("Album link options")
        .help("Album link options")
        .fixedSize()
    }
}
