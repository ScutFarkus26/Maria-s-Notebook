//
//  LibraryCensus.swift
//  Cosmic Daybook
//
//  Every record in the notebook that points at a lesson, counted so a
//  library clean-up can be checked against it (plan "Library clean-up,
//  safely", safeguard 2): take a census before a merge and after it, and
//  `LibraryCensusCompare` says whether every child's record is still there.
//
//  One row per record and lesson it points at: its kind, its id, the
//  children it is about (sorted), the lesson, its date and its state. Lists
//  of lesson ids (a lesson's prerequisites, a story's lessons) give one row
//  per lesson listed. The Up next ledger's lesson marks are read through
//  `LedgerMarks`, which the caller reads on the main actor
//  (`UpNextLedger.lessonMarks`). Ids are upper-cased so a lesson id spelled
//  two ways still matches. Read-only: nothing is written or saved.
//
//  Left out, each for a reason given in `skipped`: what holds a plan's id
//  rather than a lesson's, names rather than ids, records the app rebuilds
//  itself, and the snapshots a restore brings back.
//

import CoreData
import CryptoKit
import Foundation

nonisolated struct LibraryCensus: Codable, Sendable, Equatable {

    /// One record's tie to one lesson.
    struct Row: Codable, Sendable, Hashable {
        var kind: Kind
        /// The record's id; for a ledger mark, the child and day it is about.
        var recordID: String
        /// The lesson it points at; empty for a strand pick.
        var lessonID: String
        /// The children it is about, upper-cased and sorted; "CLASS" for a
        /// note about the whole class.
        var childIDs: [String]
        /// ISO 8601, or empty.
        var date: String
        var state: String

        /// What identifies the tie: the record and the lesson.
        var key: String { "\(kind.rawValue)|\(recordID)|\(lessonID)" }
        /// The record without its lesson, to find one that moved.
        var recordKey: String { "\(kind.rawValue)|\(recordID)" }
        var line: String { "\(key)|\(childIDs.joined(separator: ","))|\(date)|\(state)" }
    }

    /// A kind of record the census reads and why it was left out.
    struct Skipped: Codable, Sendable, Equatable {
        var what: String
        var reason: String
    }

    static let wholeClass = "CLASS"
    static let formatVersion = 1

    var version = LibraryCensus.formatVersion
    var takenAt: String
    /// Sorted by `line`.
    var rows: [Row]
    /// SHA-256 of the sorted rows: two censuses of the same records match.
    var fingerprint: String
    /// Child id → kind → how many rows name her.
    var totalsByChild: [String: [String: Int]]
    /// Lesson id → how many records point at it (the lessons themselves not counted).
    var totalsByLesson: [String: Int]
    /// Lesson id → "Name (Area › Sub-area)", for plain reports. Not in the fingerprint.
    var lessonNames: [String: String]
    /// Child id → short name. Not in the fingerprint.
    var childNames: [String: String]
    var skipped: [Skipped]

    /// The records, not counting the lessons themselves.
    var recordCount: Int { rows.count { $0.kind != .lesson } }

    init(rows: Set<Row>, lessonNames: [String: String], childNames: [String: String], takenAt: Date) {
        let sorted = rows.sorted { $0.line < $1.line }
        self.rows = sorted
        self.takenAt = BackupDateCoding.string(from: takenAt)
        self.fingerprint = Self.fingerprint(of: sorted)
        var byChild: [String: [String: Int]] = [:]
        var byLesson: [String: Int] = [:]
        for row in sorted where row.kind != .lesson {
            for child in row.childIDs { byChild[child, default: [:]][row.kind.rawValue, default: 0] += 1 }
            if !row.lessonID.isEmpty { byLesson[row.lessonID, default: 0] += 1 }
        }
        self.totalsByChild = byChild
        self.totalsByLesson = byLesson
        self.lessonNames = lessonNames
        self.childNames = childNames
        self.skipped = Self.skippedKinds
    }

    /// The same census without rows of `kinds`, its totals and fingerprint taken again.
    func leavingOut(_ kinds: Set<Kind>) -> LibraryCensus {
        var census = LibraryCensus(
            rows: Set(rows.filter { !kinds.contains($0.kind) }), lessonNames: lessonNames, childNames: childNames,
            takenAt: Date()
        )
        census.takenAt = takenAt
        return census
    }

    static func fingerprint(of rows: [Row]) -> String {
        let text = rows.map(\.line).joined(separator: "\n")
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Taking a census

    /// Every record in `context` that points at a lesson, with the ledger's
    /// lesson marks. Call on the context's queue.
    static func take(in context: NSManagedObjectContext, marks: LedgerMarks, now: Date = Date()) -> LibraryCensus {
        var builder = Builder(context: context)
        builder.addLessons(marks: marks)
        builder.addStudentRecords()
        builder.addWorkRecords()
        builder.addLessonFiles()
        builder.addLessonLinks()
        builder.addOtherLinks()
        builder.addLedger(marks)
        return LibraryCensus(
            rows: builder.rows, lessonNames: builder.lessonNames, childNames: builder.childNames, takenAt: now
        )
    }

    /// Plain counts, the largest kinds first.
    var summary: String {
        var byKind: [Kind: Int] = [:]
        for row in rows { byKind[row.kind, default: 0] += 1 }
        let lessons = byKind[.lesson] ?? 0
        let parts = byKind.filter { $0.key != .lesson }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.rawValue < $1.key.rawValue }
            .map { "\($0.value.formatted()) \($0.key.label)" }
        var text = "\(recordCount.formatted()) records point at lessons, in \(lessons.formatted()) lessons"
        text += parts.isEmpty ? "." : ": " + parts.joined(separator: ", ") + "."
        return text
    }

    /// What the census leaves out, and why.
    static let skippedKinds: [Skipped] = [
        Skipped(what: "Old track steps' lessons", reason: "kept as rows only so old backups restore; "
            + "counted when any are in the notebook (old track steps)"),
        Skipped(what: "Today's agenda order", reason: "names plans, not lessons; plans are counted"),
        Skipped(what: "A note's presentation", reason: "reaches the lesson through the plan, which is counted"),
        Skipped(what: "A work's sample work and a year-plan entry's plan",
                reason: "name other records, not lessons; those records are counted"),
        Skipped(what: "Development snapshots", reason: "hold lesson names, not ids"),
        Skipped(what: "A child's stored next lessons", reason: "rebuilt from her records, never read as a record"),
        Skipped(what: "Up next's plans written, Not given answers, returns and counts-as",
                reason: "name plans, not lessons; plans are counted"),
        Skipped(what: "Up next's Big group marks", reason: "no longer read by the app"),
        Skipped(what: "Up next marks of children no longer in the notebook",
                reason: "the ledger is read child by child, for the children in the notebook"),
        Skipped(what: "Search and Spotlight indexes", reason: "rebuilt from the records")
    ]
}

// MARK: - Kinds

nonisolated extension LibraryCensus {

    enum Kind: String, Codable, Sendable, CaseIterable, Comparable {
        case lesson
        /// A merged-away lesson's pointer to the lesson it was merged into.
        case forwarding
        case presentation, plan, work, workCheckIn, note, yearPlanEntry
        case recallCheck, recallCoveredBy, planningSuggestion, goingOut
        case sampleWork, lessonFile, parsha
        case prerequisite, relatedLesson, derivedFrom, parentStory
        case projectTemplate, projectWeek, resource, story, storyReason, trackStep
        case upNextNotReady, upNextHeld, upNextMoved, strandPick

        static func < (lhs: Kind, rhs: Kind) -> Bool { lhs.rawValue < rhs.rawValue }

        /// Kinds a backup doesn't bring back: old project plans are skipped on
        /// restore and track steps aren't backed up, so a copy restored from a
        /// backup has none (`LibraryRehearsal`). A real merge still moves them.
        static let notRestored: Set<Kind> = [.projectTemplate, .projectWeek, .trackStep]

        /// Plural, plain.
        var label: String {
            switch self {
            case .lesson: "lessons"
            case .forwarding: "merged lessons forwarding"
            case .presentation: "presentation records"
            case .plan: "presentations planned or given"
            case .work: "works"
            case .workCheckIn: "work check-ins"
            case .note: "notes"
            case .yearPlanEntry: "year-plan entries"
            case .recallCheck: "recall checks"
            case .recallCoveredBy: "recall checks covered by another lesson"
            case .planningSuggestion: "planning suggestions"
            case .goingOut: "Going Out links"
            case .sampleWork: "sample works"
            case .lessonFile: "lesson files"
            case .parsha: "parsha ties"
            case .prerequisite: "prerequisite links"
            case .relatedLesson: "related-lesson links"
            case .derivedFrom: "technique links"
            case .parentStory: "story-lesson links"
            case .projectTemplate: "project assignment templates"
            case .projectWeek: "project week links"
            case .resource: "resource links"
            case .story: "story links"
            case .storyReason: "story match reasons"
            case .trackStep: "old track steps"
            case .upNextNotReady: "Up next Not ready marks"
            case .upNextHeld: "Up next holds"
            case .upNextMoved: "Up next moves"
            case .strandPick: "strand picks"
            }
        }

        /// Singular, plain.
        var singular: String {
            switch self {
            case .lesson: "the lesson itself"
            case .forwarding: "a merged lesson's forwarding"
            case .presentation: "a presentation record"
            case .plan: "a presentation planned or given"
            case .work: "a work"
            case .workCheckIn: "a work check-in"
            case .note: "a note"
            case .yearPlanEntry: "a year-plan entry"
            case .recallCheck: "a recall check"
            case .recallCoveredBy: "a recall check covered by another lesson"
            case .planningSuggestion: "a planning suggestion"
            case .goingOut: "a Going Out link"
            case .sampleWork: "a sample work"
            case .lessonFile: "a lesson file"
            case .parsha: "a parsha tie"
            case .prerequisite: "a prerequisite link"
            case .relatedLesson: "a related-lesson link"
            case .derivedFrom: "a technique link"
            case .parentStory: "a story-lesson link"
            case .projectTemplate: "a project assignment template"
            case .projectWeek: "a project week link"
            case .resource: "a resource link"
            case .story: "a story link"
            case .storyReason: "a story match reason"
            case .trackStep: "an old track step"
            case .upNextNotReady: "an Up next Not ready mark"
            case .upNextHeld: "an Up next hold"
            case .upNextMoved: "an Up next move"
            case .strandPick: "a strand pick"
            }
        }

        /// The record is itself a lesson (its id is a lesson's), so a merge
        /// drops a link that would point a lesson at itself.
        var heldByLesson: Bool {
            switch self {
            case .forwarding, .prerequisite, .relatedLesson, .derivedFrom, .parentStory: true
            default: false
            }
        }
    }

    /// The Up next ledger's marks that name lessons, read on the main actor
    /// (`UpNextLedger.lessonMarks(childIDs:in:)`) and passed in as values.
    struct LedgerMarks: Sendable, Equatable {
        /// Child id → her Not ready entries ("lesson|yyyy-MM-dd").
        var notReady: [String: [String]] = [:]
        /// "yyyy-MM-dd#child|lesson".
        var held: [String] = []
        /// "yyyy-MM-dd#lesson|child,child".
        var postponed: [String] = []
        /// Lessons marked Not a lesson (now `isTeacherNote`).
        var notALesson: Set<String> = []
        /// Child id → subject → her strands' keys (`StrandService.key`).
        var strandPicks: [String: [String: [String]]] = [:]
    }
}
