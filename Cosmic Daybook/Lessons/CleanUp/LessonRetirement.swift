//
//  LessonRetirement.swift
//  Cosmic Daybook
//
//  A lesson merged into its twin is retired, never deleted (plan "Library
//  clean-up, safely", safeguard 1). Schema 26 has no retired flag, and this
//  step adds no schema change, so a retired lesson is marked with what the
//  model already holds:
//
//  - **Where it is filed.** It moves to a reserved strand, `strandName`,
//    under its own area (`StrandService.assign` makes the strand record).
//    The area and sub-area text survive any restore or older build, which a
//    strand id alone wouldn't (a format-47 backup restores no strands).
//  - **Where it forwards.** Its `derivedFromLessonID` names the lesson it was
//    merged into. That field otherwise means "the lesson this parsha lesson
//    draws its technique from"; the merge refuses a lesson that already
//    draws from one, so the field is free whenever a lesson is retired.
//    `DataCleanupService.repointLessonLinks` moves it with any later merge,
//    so a chain of merges forwards to the end.
//
//  `CDLesson.isGivable` leaves a retired lesson out of every record, plan,
//  picker, Up next, the Class Grid and progress counts; the lesson catalog
//  (the library screen), MCP lookups by name, Siri, album and parsha lists
//  leave it out too. Lookups by id still find it, and an old
//  `cosmicdaybook://lesson/<id>` link opens the lesson it forwards to
//  (`NotebookLink`). A real `retiredIntoLessonID` attribute would be cleaner
//  in a later schema.
//

import CoreData
import Foundation

nonisolated enum LessonRetirement {
    /// The reserved sub-area a merged-away lesson is filed under, in its own area.
    static let strandName = "Retired (merged)"

    /// Whether `sequence` is the reserved sub-area.
    static func isRetiredSequence(_ sequence: String) -> Bool {
        sequence.trimmed().caseInsensitiveCompare(strandName) == .orderedSame
    }

    /// Lessons that are not retired, for a fetch request.
    static var notRetiredPredicate: NSPredicate {
        NSPredicate(format: "NOT (sequence ==[c] %@)", strandName)
    }

    /// The lesson `lesson` forwards to: itself when it isn't retired, else
    /// the end of its chain of merges. Nil when a retired lesson's chain
    /// leads nowhere (a lesson not downloaded yet, or a loop).
    static func destination(of lesson: CDLesson) -> CDLesson? {
        var current = lesson
        var seen: Set<UUID> = []
        while current.isRetired {
            guard let id = current.id, seen.insert(id).inserted,
                  let next = current.derivedFromLesson, !next.isDeleted else { return nil }
            current = next
        }
        return current
    }
}

nonisolated extension CDLesson {
    /// Merged into another lesson and kept only so its id still resolves
    /// (`LessonRetirement`).
    var isRetired: Bool { LessonRetirement.isRetiredSequence(sequence) }
}
