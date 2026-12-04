// LibraryModel+Outline.swift
// The library's sidebar: each album (area) with its count and its strands in
// taught order (the strands' places, Step 3), and the notes for you that
// open the album rather than a strand (board 7: "Introduction and notes").

import CoreData
import Foundation

extension LibraryModel {

    /// Rebuilds the sidebar from `lessons` (every lesson in memory, in any
    /// order). Merged-away lessons and their reserved strand never show.
    func reloadOutline(from lessons: [CDLesson]) {
        let fresh = Self.outline(of: lessons)
        if fresh != areas { areas = fresh }
    }

    /// The sidebar's albums for `lessons`, in the saved area order.
    static func outline(of lessons: [CDLesson]) -> [AreaEntry] {
        let live = lessons.filter { !$0.isDeleted && !$0.isRetired && !$0.area.trimmed().isEmpty }
        let byArea = Dictionary(grouping: live) { $0.area.trimmed().lowercased() }
        return LessonsViewModel().areas(from: live).compactMap { area in
            guard let areaLessons = byArea[area.trimmed().lowercased()] else { return nil }
            let filing = filing(ofArea: area, lessons: areaLessons)
            return AreaEntry(
                name: area,
                count: areaLessons.count,
                notesCount: filing.areaNotes.count,
                strands: filing.strands.map { StrandEntry(area: area, name: $0.name, count: $0.count) }
            )
        }
    }

    /// How one area's lessons sit in the sidebar.
    struct AreaFiling {
        /// Strands in taught order, with their lesson-and-note counts. An
        /// empty name is the area's lessons filed under no strand.
        var strands: [(name: String, count: Int)] = []
        /// Notes for the whole album, in order: those in an "Introduction"
        /// strand, then those filed under no strand.
        var areaNotes: [CDLesson] = []
    }

    /// Board 7's rule: a note for you filed under no strand, or in a strand
    /// named "Introduction…", belongs to the whole album. Such a strand shows
    /// in the sidebar only for lessons it holds besides notes.
    static func filing(ofArea area: String, lessons: [CDLesson]) -> AreaFiling {
        var filing = AreaFiling()
        var unfiledNotes: [CDLesson] = []
        // One row per strand name: twins and spellings differing only in case are one strand.
        var seen = Set<String>()
        for sequence in LessonRepository.orderedSequences(inArea: area, from: lessons)
        where seen.insert(sequence.normalizedForComparison()).inserted {
            let unfiled = LessonRepository.isUngroupedLabel(sequence)
            let inStrand = LessonRepository.lessonsInSequence(sequence, area: area, from: lessons)
            guard !inStrand.isEmpty else { continue }
            if unfiled || isIntroductionStrand(sequence) {
                let notes = inStrand.filter(\.isTeacherNote)
                if unfiled { unfiledNotes = notes } else { filing.areaNotes += notes }
                let lessonCount = inStrand.count - notes.count
                if lessonCount > 0 { filing.strands.append((unfiled ? "" : sequence, lessonCount)) }
            } else {
                filing.strands.append((sequence, inStrand.count))
            }
        }
        filing.areaNotes += unfiledNotes
        return filing
    }

    /// "Introduction", "Introductions", "Introduction and Notes": a strand
    /// that opens the album rather than teaching a run of lessons.
    nonisolated static func isIntroductionStrand(_ name: String) -> Bool {
        name.normalizedForComparison().hasPrefix("introduction")
    }
}
