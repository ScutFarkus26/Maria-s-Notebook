// LessonAlbumLinks.swift
// A lesson's plain link to the album page it is written up on
// (`CDLesson.albumLink`: the album's file, the page, and the outline title
// there). Claude sets one through `update_lesson` (`album_id` /
// `album_page`); the lesson page's Album row opens and removes it; the album
// reader lists the lessons linked to its page; and a revised PDF re-points
// links by their title. Nothing guesses a link: the scored matcher and its
// review sheet were retired in plan "Library essentials", Step 4.

import CoreData
import Foundation
import OSLog

enum LessonAlbumLinks {

    /// Why `link(toPage:ofAlbum:in:)` found no page to link.
    enum LinkProblem: Error, Equatable {
        /// No album is set up on this device.
        case noAlbums
        /// No album has that filename or title.
        case noSuchAlbum
        /// The album has no such page.
        case noSuchPage(pageCount: Int)
    }

    // MARK: Setting and removing

    /// Sets or clears the lesson's link without saving: the caller's save
    /// carries it. Returns whether anything changed.
    @discardableResult
    static func set(_ link: AlbumLink?, on lesson: CDLesson) -> Bool {
        guard lesson.albumLink != link else { return false }
        lesson.albumLink = link
        return true
    }

    /// Clears a lesson's link and saves: the lesson page's Remove Link.
    static func unlink(_ lesson: CDLesson, in context: NSManagedObjectContext) {
        lesson.albumLink = nil
        context.safeSave()
    }

    // MARK: Finding the page

    /// The album an argument names: its filename (the `album` of an
    /// `[albumPage …]` citation), in any case, or else its title.
    static func album(named name: String, in albums: [Album]) -> Album? {
        let name = name.trimmed()
        return albums.first { $0.id == name }
            ?? albums.first { $0.id.caseInsensitiveCompare(name) == .orderedSame }
            ?? albums.first { $0.title.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// The link to one page of an album, the page one-based as a citation
    /// prints it. The outline title is kept only when an outline entry starts
    /// on that page: `reresolvePages` re-points a link to the nearest page
    /// starting an entry with its title, so a page inside an entry keeps its
    /// number instead (with that entry's title it would move to the entry's
    /// first page at the next load).
    static func link(toPage page: Int, ofAlbum name: String, in albums: [Album]) -> Result<AlbumLink, LinkProblem> {
        guard !albums.isEmpty else { return .failure(.noAlbums) }
        guard let album = album(named: name, in: albums) else { return .failure(.noSuchAlbum) }
        guard page >= 1, page <= album.pageCount else { return .failure(.noSuchPage(pageCount: album.pageCount)) }
        let pageIndex = page - 1
        let title = album.lessons.first { $0.pageIndex == pageIndex }?.title
        return .success(AlbumLink(albumID: album.id, pageIndex: pageIndex, lessonTitle: title))
    }

    // MARK: Re-resolution

    /// Re-points a lesson's page number after the guide drops in a revised
    /// PDF whose pagination has shifted. The outline title is the anchor:
    /// a link whose page still starts an entry with its title stays put, so
    /// a title the outline repeats ("Extensions", "Introduction") keeps the
    /// right one; otherwise it moves to the entry with its title nearest
    /// the old page. If the title is gone, or the link has none, the page is
    /// left alone rather than guessed at.
    @discardableResult
    static func reresolvePages(in album: Album, context: NSManagedObjectContext) -> Int {
        let lessons = CDLesson.lessonsInAlbum(album.id, context: context)
        guard !lessons.isEmpty else { return 0 }
        var moved = 0
        for lesson in lessons {
            guard let title = lesson.albumLessonTitle, !title.isEmpty else { continue }
            let stored = Int(lesson.albumPageIndex)
            let entries = album.lessons.filter { $0.title == title }
            guard !entries.contains(where: { $0.pageIndex == stored }),
                  let nearest = entries.min(by: { abs($0.pageIndex - stored) < abs($1.pageIndex - stored) })
            else { continue }
            lesson.albumPageIndex = Int32(nearest.pageIndex)
            moved += 1
        }
        if moved > 0 {
            context.safeSave()
            Logger.albums.notice(
                "Re-resolved \(moved, privacy: .public) lesson link(s) in \(album.id, privacy: .public)")
        }
        return moved
    }
}
