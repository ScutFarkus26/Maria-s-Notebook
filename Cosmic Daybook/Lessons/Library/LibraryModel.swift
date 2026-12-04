// LibraryModel.swift
// What the lesson library shows (plan "Library essentials", Step 5): the
// sidebar's Coming up lists and albums with their strands, the chosen list
// in the middle, and the standing of the lesson open on the right.
//
// The sidebar is read off lessons already in memory (the workspace's lesson
// catalog). A strand's list costs one fetch of its lessons with their files
// and one read of the record for them, when the strand is chosen, never per
// row drawn. Up next is read the way Today reads it (`UpNextLoader` and
// `UpNextEngine`), but never written: the library only looks.
//
// Split: +Outline (the sidebar), +Content (a strand's list and a lesson's
// standing), +UpNext (this week's lessons).

import CoreData
import Foundation
import Observation

@Observable
@MainActor
final class LibraryModel {

    // MARK: - Sidebar

    /// One album (an area) in the sidebar.
    struct AreaEntry: Identifiable, Hashable {
        let name: String
        /// Every lesson and note in it.
        let count: Int
        /// Its notes for you that belong to no strand of lessons.
        let notesCount: Int
        let strands: [StrandEntry]
        var id: String { name }
    }

    /// One strand of an album in the sidebar.
    struct StrandEntry: Identifiable, Hashable {
        let area: String
        /// Empty for the area's lessons filed under no strand.
        let name: String
        /// Its lessons and notes.
        let count: Int
        var id: String { "\(area)|\(name)" }
        var title: String { LibraryModel.strandTitle(name) }
        var source: LibrarySource { .strand(area: area, name: name) }
    }

    var areas: [AreaEntry] = []

    // MARK: - The middle column

    /// One lesson or note in a list.
    struct Row: Identifiable, Hashable {
        let lesson: CDLesson
        /// Its number among the strand's lessons; nil for a note for you.
        let number: Int?
        /// Children with a presentation on record.
        let hadCount: Int
        /// Children whose Up next pick it is this week, by name.
        let nextFor: [String]
        let hasPages: Bool
        /// A plan for it is open (planned, not yet given).
        let isPlanned: Bool
        var id: NSManagedObjectID { lesson.objectID }
        var lessonID: UUID? { lesson.id }
    }

    /// A section heading (`CDLesson.section`) and its rows; an empty name has
    /// no heading.
    struct Band: Identifiable, Hashable {
        let index: Int
        let name: String
        let rows: [Row]
        var id: Int { index }
    }

    /// A strand's list, or an album's notes.
    struct Content: Hashable {
        let source: LibrarySource
        let title: String
        /// Pinned on top: "Read first · not part of any record".
        let notes: [Row]
        let bands: [Band]
        /// The strand is switched to Whole class for now.
        var isWholeClass = false
        /// Its lessons with those that share one file counted once (Step 6).
        var stepCount: Int?

        var lessonRows: [Row] { bands.flatMap(\.rows) }

        /// "10 lessons · 1 note for you", or "51 lessons → about 10 steps".
        var countLine: String {
            var parts: [String] = []
            let lessons = lessonRows.count
            if lessons > 0 || notes.isEmpty {
                parts.append(StrandInterest.countLine(lessons: lessons, steps: stepCount ?? lessons))
            }
            if !notes.isEmpty { parts.append(notes.count == 1 ? "1 note for you" : "\(notes.count) notes for you") }
            return parts.joined(separator: " · ")
        }

        /// The rows a chip leaves, sections kept (an emptied one is dropped).
        /// Notes stay: a chip narrows lessons only.
        func bands(keeping chip: LibraryChip?) -> [Band] {
            guard let chip else { return bands }
            return bands.compactMap { band in
                let rows = band.rows.filter { chip.keeps(hasPages: $0.hasPages, isPlanned: $0.isPlanned) }
                return rows.isEmpty ? nil : Band(index: band.index, name: band.name, rows: rows)
            }
        }
    }

    /// What the middle column shows; nil until a source is chosen.
    var source: LibrarySource?
    var content: Content?
    /// A cultural album's open strands, when that is the source (Step 6).
    var interest: StrandInterest.Board?

    // MARK: - Coming up

    /// One of this week's Up next lessons.
    struct UpNextEntry: Identifiable, Hashable {
        let row: Row
        let subject: UpNextSubject
        let strandName: String
        /// Its place in its strand ("3/3"), when it has one.
        let place: String?
        /// The first day it is on the line.
        let day: Date
        /// The subject is "When ready": the children are those marked ready.
        let isWhenReady: Bool
        var id: NSManagedObjectID { row.id }
    }

    struct UpNextGroup: Identifiable, Hashable {
        let subject: UpNextSubject
        let entries: [UpNextEntry]
        var id: UpNextSubject { subject }
    }

    /// This week's Up next lessons by subject, in the order the subjects rotate.
    var upNext: [UpNextGroup] = []
    /// How many lessons that is, and how many have no pages.
    var upNextCount: Int { upNext.reduce(0) { $0 + $1.entries.count } }
    var noPagesCount: Int { upNext.reduce(0) { $0 + $1.entries.filter { !$0.row.hasPages }.count } }

    /// Up next's week: lesson id (`uuidString`) → who has it next and when.
    struct NextPlace: Hashable {
        var childIDs: [String]
        var day: Date
        var isWholeClass: Bool
    }
    var nextByLesson: [String: NextPlace] = [:]

    // MARK: - The class

    /// The enrolled children counts are taken over (test students and those
    /// who left are out), id (`uuidString`) → short name.
    var roster: [String: String] = [:]
    /// The same children, for Add a child's picker.
    var rosterStudents: [CDStudent] = []

    // MARK: - The open lesson

    var selectedLessonID: UUID?
    var chip: LibraryChip?

    // MARK: - Names

    /// A strand's name on screen: "Other" for lessons filed under none.
    nonisolated static func strandTitle(_ name: String) -> String {
        name.trimmed().isEmpty ? "Other" : name
    }
}
