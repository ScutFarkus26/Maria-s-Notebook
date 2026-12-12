// AlbumPageThumbnail.swift
// A small render of one album page, for a lesson's Album row. It lived in
// the album match sheet until that sheet was retired (plan "Library
// essentials", Step 4).

import SwiftUI

/// A small render of one album page, so the guide can see what a lesson is
/// linked to without opening the album.
///
/// Drawn off the main actor from the album's file (`Album.renderPage`) and kept
/// in the shared `ImageCache` under the album, the page, the file's
/// modification date and the render size, so a revisit is a lookup and a
/// revised PDF draws afresh (2026-12-11). Until then each visit opened the
/// whole album on the main actor (`Album.document`) to draw every thumbnail.
struct AlbumPageThumbnail: View {
    @Environment(AlbumLibrary.self) private var library
    let albumID: String
    let pageIndex: Int
    var width: CGFloat = 46

    @State private var image: PlatformImage?

    var body: some View {
        Group {
            if let image {
                #if os(macOS)
                Image(nsImage: image).resizable()
                #else
                Image(uiImage: image).resizable()
                #endif
            } else {
                Rectangle().fill(.quaternary)
            }
        }
        .aspectRatio(3.0 / 4.0, contentMode: .fit)
        .frame(width: width)
        .clipRounded(4)
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.quaternary))
        .accessibilityHidden(true)
        .task(id: "\(albumID)|\(pageIndex)") {
            guard image == nil, let url = library.album(id: albumID)?.url else { return }
            let size = CGSize(width: width * 3, height: width * 4)
            let key = await AlbumPageThumbnailCache.key(
                albumID: albumID, pageIndex: pageIndex, url: url, size: size
            ) as NSString
            if let cached = ImageCache.shared.object(forKey: key) {
                image = cached
                return
            }
            guard let bitmap = await AlbumPageThumbnailCache.render(
                url: url, pageIndex: pageIndex, size: size
            ) else { return }
            let rendered = Album.coverImage(from: bitmap)
            ImageCache.shared.setObject(rendered, forKey: key, cost: ImageCache.estimatedCost(for: rendered))
            image = rendered
        }
    }
}

/// The off-main-actor half of `AlbumPageThumbnail`: the cache key, which reads
/// the album file's modification date, and the render.
nonisolated enum AlbumPageThumbnailCache {

    /// The thumbnail's `ImageCache` key: the album, the page, when the file
    /// last changed and the render size. A file whose date can't be read keys
    /// as 0, and draws again only once the cache lets it go.
    @concurrent
    static func key(albumID: String, pageIndex: Int, url: URL, size: CGSize) async -> String {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let modified = (attributes?[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
        return "albumPage|\(albumID)|\(pageIndex)|\(modified)|\(Int(size.width))x\(Int(size.height))"
    }

    /// Draws the page (`Album.renderPage`) off the main actor.
    @concurrent
    static func render(url: URL, pageIndex: Int, size: CGSize) async -> CGImage? {
        Album.renderPage(url: url, pageIndex: pageIndex, size: size)
    }
}
