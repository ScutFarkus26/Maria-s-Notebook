import CoreGraphics
import Foundation
import PDFKit
import Testing
@testable import CosmicDaybook

/// A lesson's album page thumbnail is drawn off the main actor from the
/// album's file and kept in the shared image cache (2026-12-11), where each
/// visit used to open the whole album on the main actor. It must draw the
/// same page, and its cache key must change whenever the picture could.
@Suite("Album page thumbnails")
@MainActor
struct AlbumPageThumbnailTests {

    private let size = CGSize(width: 114, height: 152)

    @Test("The off-main render draws the same pixels the open album's page did")
    func renderMatchesOpenDocument() async throws {
        let dir = try AlbumTestSupport.makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try AlbumTestSupport.writeAlbum(named: "Math Album.pdf", in: dir,
                                                  outline: AlbumTestSupport.sampleOutline)

        // The way the thumbnail drew before: the album's document, on the main actor.
        let document = try #require(PDFDocument(url: url))
        let page = try #require(document.page(at: 2))
        let legacy = withExtendedLifetime(document) { page.thumbnail(of: size, for: .mediaBox) }
        let legacyBitmap = try #require(AlbumTestSupport.bitmap(of: legacy))

        let bitmap = try #require(await AlbumPageThumbnailCache.render(url: url, pageIndex: 2, size: size))
        #expect(bitmap.width == legacyBitmap.width)
        #expect(bitmap.height == legacyBitmap.height)
        let pixels = AlbumTestSupport.rgba(bitmap)
        #expect(pixels == AlbumTestSupport.rgba(legacyBitmap))
        #expect(Set(stride(from: 0, to: pixels.count, by: 4).map { pixels[$0] }).count > 1, "a real render")
    }

    @Test("A page past the end, or a file that's gone, draws nothing")
    func missingPageDrawsNothing() async throws {
        let dir = try AlbumTestSupport.makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try AlbumTestSupport.writeAlbum(named: "Math Album.pdf", in: dir, pageCount: 4,
                                                  outline: AlbumTestSupport.sampleOutline)
        #expect(await AlbumPageThumbnailCache.render(url: url, pageIndex: 4, size: size) == nil)
        let gone = dir.appendingPathComponent("Gone Album.pdf")
        #expect(await AlbumPageThumbnailCache.render(url: gone, pageIndex: 0, size: size) == nil)
    }

    @Test("The cache key holds for the same page and file, and changes with the page, size or file's date")
    func keyFollowsWhatTheImageDependsOn() async throws {
        let dir = try AlbumTestSupport.makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try AlbumTestSupport.writeAlbum(named: "Math Album.pdf", in: dir,
                                                  outline: AlbumTestSupport.sampleOutline)
        func key(page: Int = 1, size: CGSize? = nil) async -> String {
            await AlbumPageThumbnailCache.key(
                albumID: "Math Album.pdf", pageIndex: page, url: url, size: size ?? self.size
            )
        }

        let first = await key()
        #expect(await key() == first)
        #expect(await key(page: 2) != first)
        #expect(await key(size: CGSize(width: 138, height: 184)) != first)

        // A revised PDF: the file's modification date moves.
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: 3600)], ofItemAtPath: url.path
        )
        #expect(await key() != first)
    }
}
