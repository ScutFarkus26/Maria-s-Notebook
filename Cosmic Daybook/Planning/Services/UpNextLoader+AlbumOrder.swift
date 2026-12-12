//
//  UpNextLoader+AlbumOrder.swift
//  Cosmic Daybook
//
//  Pick a strand's order: each area's strands in album order (Danny,
//  2026-12-11: "the strands should be in the order of my album"). A strand
//  with lessons linked to album pages sits by its earliest page (album files
//  by name, so "Math Part 1" before "Part 2"); one with no linked lesson
//  comes after those, in the library's order (`CDStrand.orderIndex`, with the
//  key-value order for names that aren't strands yet). The engine reads the
//  result as `UpNextInput.strandOrder`.
//

import CoreData
import Foundation

extension UpNextLoader {

    /// Each strand's slot among its area's strands.
    func strandOrder(_ library: Library, lessons all: [CDLesson]) -> [UpNextStrand: Int] {
        let pages = Self.earliestPages(library, lessons: all)
        var result: [UpNextStrand: Int] = [:]
        for inArea in Dictionary(grouping: library.strandLessons.keys, by: { $0.area.lowercased() }).values {
            let place = libraryPlaces(inArea)
            let ordered = inArea.sorted { lhs, rhs in
                switch (pages[lhs], pages[rhs]) {
                case let (left?, right?) where left != right: return left < right
                case (.some, nil): return true
                case (nil, .some): return false
                default: return (place[lhs] ?? Int.max) < (place[rhs] ?? Int.max)
                }
            }
            for (slot, strand) in ordered.enumerated() { result[strand] = slot }
        }
        return result
    }

    /// Each strand's earliest album page among its lessons that have one.
    private static func earliestPages(_ library: Library, lessons all: [CDLesson]) -> [UpNextStrand: AlbumSpot] {
        var pages: [UpNextStrand: AlbumSpot] = [:]
        for lesson in all {
            guard let id = lesson.id?.uuidString, let strand = library.lessons[id]?.strand,
                  let link = lesson.albumLink else { continue }
            let spot = AlbumSpot(album: link.albumID, page: link.pageIndex)
            if pages[strand].map({ spot < $0 }) ?? true { pages[strand] = spot }
        }
        return pages
    }

    /// One area's strands' slots in the order the library shows them; every
    /// strand gets one (names the saved order lacks come after it, by name).
    private func libraryPlaces(_ inArea: [UpNextStrand]) -> [UpNextStrand: Int] {
        guard let spelled = inArea.first?.area else { return [:] }
        let byName = inArea.map(\.sequence).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        var place: [UpNextStrand: Int] = [:]
        let shown = FilterOrderStore.loadSequenceOrder(for: spelled, existing: byName, in: context)
        for (slot, name) in shown.enumerated() {
            let strand = UpNextStrand(area: spelled, sequence: name)
            if place[strand] == nil, inArea.contains(strand) { place[strand] = slot }
        }
        return place
    }
}

extension UpNextLoader.Library {

    /// What only Pick a strand reads: prerequisites and album order.
    func fillPickAStrand(_ input: inout UpNextInput) {
        input.prerequisites = prerequisites
        input.strandOrder = strandOrder
    }
}

/// Where a lesson is written up: an album file and its zero-based page.
private struct AlbumSpot: Comparable {
    let album: String
    let page: Int

    static func < (lhs: AlbumSpot, rhs: AlbumSpot) -> Bool {
        let byAlbum = lhs.album.localizedStandardCompare(rhs.album)
        return byAlbum == .orderedSame ? lhs.page < rhs.page : byAlbum == .orderedAscending
    }
}
