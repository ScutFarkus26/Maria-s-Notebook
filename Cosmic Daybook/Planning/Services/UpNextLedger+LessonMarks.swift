//
//  UpNextLedger+LessonMarks.swift
//  Cosmic Daybook
//
//  The ledger's marks that name a lesson, for the library clean-up (plan
//  "Library clean-up, safely"): read as values for `LibraryCensus`, and moved
//  from a merged-away lesson to the one it was merged into
//  (`LessonMergeService.ledgerChanges`), or back again by an undo.
//

import CoreData
import Foundation

extension UpNextLedger {

    /// The children's Not ready marks, the holds, the moves, the Not a
    /// lesson marks and the strand picks, as stored. The picks are read as
    /// Up next reads them: the records in `context` (read fresh) over the
    /// key-value picks.
    func lessonMarks(childIDs: [String], in context: NSManagedObjectContext) -> LibraryCensus.LedgerMarks {
        var ledger = self
        ledger.picks = .records(in: context)
        var marks = LibraryCensus.LedgerMarks()
        for child in childIDs {
            let entries = read(Self.notReadyKey(child))
            if !entries.isEmpty { marks.notReady[child] = entries }
            var picks: [String: [String]] = [:]
            for (subject, strands) in ledger.strandPicks(for: child) where !strands.isEmpty {
                picks[subject.rawValue] = strands.map {
                    StrandService.key(area: $0.area, name: $0.sequence) ?? "\($0.area)|\($0.sequence)"
                }.sorted()
            }
            if !picks.isEmpty { marks.strandPicks[child] = picks }
        }
        marks.held = read(Self.heldKey)
        marks.postponed = read(Self.postponedKey)
        marks.notALesson = Set(read(Self.notALessonKey))
        return marks
    }

    /// Makes a merge's changes to the marks, or with `reversed` puts them
    /// back: an entry is taken out only if it is there, and added only if
    /// it isn't.
    func apply(_ changes: [LessonMergeService.LedgerChange], reversed: Bool = false) {
        for change in changes {
            let key = Self.key(for: change.place)
            let (out, back) = reversed ? (change.added, change.removed) : (change.removed, change.added)
            var entries = read(key)
            let before = entries
            entries.removeAll { out.contains($0) }
            for entry in back where !entries.contains(entry) { entries.append(entry) }
            guard entries != before else { continue }
            write(key, entries.isEmpty ? nil : entries)
        }
    }

    static func key(for place: LessonMergeService.LedgerPlace) -> String {
        switch place {
        case .notReady(let child): notReadyKey(child)
        case .held: heldKey
        case .postponed: postponedKey
        }
    }
}
