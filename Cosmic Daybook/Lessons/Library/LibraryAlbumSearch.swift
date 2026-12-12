// LibraryAlbumSearch.swift
// The Lessons search field also searches the album pages (plan "Lessons view
// A + Albums fold"): lessons first, then "In the albums", found by the same
// engine Claude's album tools use (`AlbumSearchEngine` over
// `AlbumLibrary.corpus()`). Scopes: Everywhere, This album (the open area's
// albums) and This strand (pages of the strand's own lessons). A page result
// opens the lesson linked to it on its Original album tab, or the page alone
// when no lesson is.
//
// The album library opens only when a search actually runs, never when the
// screen appears; the page → lesson lookup is built once per search.

import CoreData
import Foundation

/// Where a Lessons search looks.
nonisolated enum LibrarySearchScope: String, CaseIterable, Identifiable, Sendable {
    case everywhere, thisAlbum, thisStrand

    var id: String { rawValue }

    var title: String {
        switch self {
        case .everywhere: "Everywhere"
        case .thisAlbum: "This album"
        case .thisStrand: "This strand"
        }
    }
}

/// One album page found, with the lesson linked to it when there is one.
struct LibraryAlbumHit: Identifiable {
    let hit: AlbumSearchHit
    let lessonID: UUID?
    var id: String { "\(hit.albumID)|\(hit.pageIndex)" }
    /// "Math Part 1, p. 175 · The Decanomial".
    var place: String { "\(hit.albumTitle), p. \(hit.pageIndex + 1) · \(hit.lessonTitle)" }
}

@MainActor
enum LibraryAlbumSearch {

    /// The lessons a scope keeps, for the open source's area and strand.
    static func lessons(_ found: [CDLesson], scope: LibrarySearchScope, source: LibrarySource?) -> [CDLesson] {
        switch scope {
        case .everywhere:
            return found
        case .thisAlbum:
            guard let area = source?.area else { return found }
            return found.filter { LessonRepository.sameFiling($0.area, area) }
        case .thisStrand:
            guard case .strand(let area, let name) = source else { return found }
            return found.filter {
                LessonRepository.sameFiling($0.area, area) && LessonRepository.sameFiling($0.sequence, name)
            }
        }
    }

    /// Album pages matching `query` in the scope. Opens the album library if
    /// it isn't open yet; while it loads, finds nothing.
    static func search(
        _ query: String, scope: LibrarySearchScope, source: LibrarySource?, lessons: [CDLesson],
        library: AlbumLibrary
    ) async -> [LibraryAlbumHit] {
        let trimmed = query.trimmed()
        guard trimmed.count >= 2 else { return [] }
        library.bootstrapIfNeeded()
        guard library.state == .ready else { return [] }

        let linked = Linked(lessons: lessons)
        let scoped = scopedLessons(lessons, scope: scope, source: source)
        let albumIDs = scoped.map { Set($0.compactMap { $0.albumLink?.albumID }) }

        var corpus = await library.corpus()
        if let albumIDs { corpus.albums = corpus.albums.filter { albumIDs.contains($0.id) } }
        guard !Task.isCancelled, !corpus.albums.isEmpty else { return [] }
        let found = await Task.detached(priority: .userInitiated) {
            AlbumSearchEngine.search(query: trimmed, corpus: corpus, notes: [], albumFilter: nil)
        }.value
        guard !Task.isCancelled else { return [] }

        var seen = Set<String>()
        var hits: [LibraryAlbumHit] = []
        for hit in found.lessonHits + found.pageGroups.flatMap(\.hits) {
            let key = "\(hit.albumID)|\(hit.pageIndex)"
            guard seen.insert(key).inserted else { continue }
            let lesson = linked.lesson(albumID: hit.albumID, page: hit.pageIndex, album: library.album(id: hit.albumID))
            if scope == .thisStrand, let scoped {
                guard let lesson, scoped.contains(where: { $0.objectID == lesson.objectID }) else { continue }
            }
            hits.append(LibraryAlbumHit(hit: hit, lessonID: lesson?.id))
        }
        return hits
    }

    /// The lessons whose albums a scope searches; nil for every album.
    private static func scopedLessons(
        _ lessons: [CDLesson], scope: LibrarySearchScope, source: LibrarySource?
    ) -> [CDLesson]? {
        guard scope != .everywhere, source?.area != nil else { return nil }
        let live = lessons.filter { !$0.isDeleted && !$0.isRetired }
        return Self.lessons(live, scope: scope, source: source)
    }

    /// The lesson linked to an album page: the one linked to that very page,
    /// else one linked inside the same album lesson (the outline entry the
    /// page belongs to).
    static func linkedLesson(albumID: String, page: Int, lessons: [CDLesson], album: Album?) -> CDLesson? {
        Linked(lessons: lessons).lesson(albumID: albumID, page: page, album: album)
    }

    /// Every linked lesson by album, read once.
    private struct Linked {
        let byAlbum: [String: [(page: Int, lesson: CDLesson)]]

        init(lessons: [CDLesson]) {
            var byAlbum: [String: [(page: Int, lesson: CDLesson)]] = [:]
            for lesson in lessons where !lesson.isDeleted && !lesson.isRetired {
                guard let link = lesson.albumLink else { continue }
                byAlbum[link.albumID, default: []].append((link.pageIndex, lesson))
            }
            self.byAlbum = byAlbum.mapValues { $0.sorted { $0.page < $1.page } }
        }

        func lesson(albumID: String, page: Int, album: Album?) -> CDLesson? {
            guard let linked = byAlbum[albumID] else { return nil }
            if let exact = linked.first(where: { $0.page == page }) { return exact.lesson }
            guard let album else { return nil }
            let range = album.lessonRange(forPage: page)
            return linked.first { range.contains($0.page) }?.lesson
        }
    }
}
