//
//  LessonMergeService.swift
//  Cosmic Daybook
//
//  Merges one lesson into its twin without losing a child's record (plan
//  "Library clean-up, safely", safeguards 1 and 3). Every record the census
//  counts that points at the retired lesson is pointed at the kept one: the
//  children's presentations, plans, works, notes, year-plan entries, recall
//  checks and planning suggestions; its sample works, files and parsha ties;
//  other lessons', stories', resources', projects' and Going Out's links; and
//  the Up next ledger's marks. A child with records on both lessons keeps
//  both. The retired lesson is never deleted: it moves to the reserved
//  sub-area and forwards to the kept one (`LessonRetirement`).
//
//  `plan` reads only, so a dry run is the plan. `apply` makes the plan's
//  changes without saving; `LibraryCleanUp.merge` saves once and keeps the
//  changes as an undo list (`UndoList`), which `undo` puts back exactly.
//  `DataCleanupService.mergeLesson` is not used: it folds records into one
//  and misses most of these kinds.
//

import CoreData
import Foundation

nonisolated enum LessonMergeService {

    /// One value a merge writes: the record, the field, what it held and
    /// what the merge put there.
    struct Change: Codable, Sendable, Equatable {
        var entity: String
        var recordID: String
        var field: String
        var old: Value
        var new: Value
    }

    /// A field's value, as an undo list keeps it.
    enum Value: Codable, Sendable, Equatable {
        case none
        case text(String)
        case uuid(UUID)
        case integer(Int64)
        case real(Double)
        /// A to-one relationship to a lesson, by the lesson's id.
        case lesson(String)
    }

    /// Where in the Up next ledger a merge changes entries: a child's Not
    /// ready marks, the holds or the moves.
    enum LedgerPlace: Codable, Sendable, Equatable, Hashable {
        case notReady(String)
        case held
        case postponed
    }

    /// The Up next ledger's entries under one key that a merge changes.
    struct LedgerChange: Codable, Sendable, Equatable {
        var place: LedgerPlace
        var removed: [String]
        var added: [String]
    }

    /// What a merge would do, for the dry run and the real run alike.
    struct Plan: Sendable {
        var retiredID: String
        var keptID: String
        var retiredLabel: String
        var keptLabel: String
        var changes: [Change]
        var ledgerChanges: [LedgerChange]
        /// Every census row that points at the retired lesson: what moves.
        var moving: [LibraryCensus.Row]
        /// Every census row that points at the kept lesson already.
        var alreadyOnKept: [LibraryCensus.Row]
        /// Ids of the reserved strand the retired lesson moves to, and
        /// whether the merge makes it.
        var retiredStrandID: String
        var makesRetiredStrand: Bool
        var childNames: [String: String]
        /// Plain lines about what else changes.
        var notes: [String]
    }

    /// Everything a merge changed, to put back with `undo`.
    struct UndoList: Codable, Sendable, Equatable {
        var version = 1
        var madeAt: String
        var retiredID: String
        var keptID: String
        var retiredLabel: String
        var keptLabel: String
        /// The backup made before the merge, by file name.
        var backupName: String?
        var changes: [Change]
        var ledgerChanges: [LedgerChange]
        /// The reserved strand the merge made, deleted again by `undo` when
        /// no lesson is filed in it.
        var madeStrandID: String?
    }

    enum MergeError: LocalizedError, Equatable {
        case sameLesson
        case notFound(String)
        case alreadyRetired(String)
        case keptRetired(String)
        case keptIsNote(String)
        case drawsFromAnother(String)
        case parshaTieNotMade(String)
        case unsavedEdits
        case recordChanged(String)

        var errorDescription: String? {
            switch self {
            case .sameLesson: "A lesson can't be merged into itself. Give two different lessons."
            case .notFound(let id): "No lesson with id \(id) was found."
            case .alreadyRetired(let name): "\(name) was already merged into another lesson."
            case .keptRetired(let name):
                "\(name) was merged into another lesson itself. Merge into the lesson it was merged into."
            case .keptIsNote(let name):
                "\(name) is a note for the guide, not a lesson, so records can't move to it."
            case .drawsFromAnother(let name):
                "\(name) draws its technique from another lesson. Clear that link first, then merge it."
            case .parshaTieNotMade(let name):
                "\(name)'s parsha tie hasn't been brought up to date yet. Open the app once so it finishes, "
                    + "then try again."
            case .unsavedEdits: "The notebook has edits that aren't saved yet. Try again in a moment."
            case .recordChanged(let what):
                "A record changed while the merge was being prepared (\(what)). Nothing was changed. Try again."
            }
        }
    }

    // MARK: - Planning

    /// What merging `retiredID` into `keptID` would change. Reads only.
    static func plan(
        retired retiredID: String, kept keptID: String, in context: NSManagedObjectContext,
        marks: LibraryCensus.LedgerMarks
    ) throws -> Plan {
        let (retired, kept) = try lessons(retiredID, keptID, in: context)
        var planner = Planner(context: context, retired: retired, kept: kept)
        planner.repointChildrenRecords()
        planner.repointLessonParts()
        planner.repointLessonLinks()
        planner.repointOtherLinks()
        try planner.retire()

        let census = LibraryCensus.take(in: context, marks: marks)
        let retiredKey = LibraryCensus.normalized(planner.retiredID)
        let keptKey = LibraryCensus.normalized(planner.keptID)
        let moving = census.rows.filter { $0.lessonID == retiredKey && $0.kind != .lesson }
        var plan = Plan(
            retiredID: planner.retiredID, keptID: planner.keptID,
            retiredLabel: LibraryCensus.label(of: retired), keptLabel: LibraryCensus.label(of: kept),
            changes: planner.changes,
            ledgerChanges: ledgerChanges(in: marks, from: planner.retiredID, to: planner.keptID),
            moving: moving,
            alreadyOnKept: census.rows.filter { $0.lessonID == keptKey && $0.kind != .lesson },
            retiredStrandID: planner.retiredStrandID, makesRetiredStrand: planner.makesRetiredStrand,
            childNames: census.childNames, notes: planner.notes
        )
        plan.notes += yearPlanNotes(plan)
        return plan
    }

    private static func lessons(
        _ retiredID: String, _ keptID: String, in context: NSManagedObjectContext
    ) throws -> (CDLesson, CDLesson) {
        func lesson(_ id: String) throws -> CDLesson {
            guard let uuid = UUID(uuidString: id.trimmed()), let lesson = context.object(CDLesson.self, id: uuid),
                  !lesson.isDeleted else { throw MergeError.notFound(id) }
            return lesson
        }
        let retired = try lesson(retiredID)
        let kept = try lesson(keptID)
        guard retired.objectID != kept.objectID else { throw MergeError.sameLesson }
        guard !retired.isRetired else { throw MergeError.alreadyRetired(retired.name) }
        guard !kept.isRetired else { throw MergeError.keptRetired(kept.name) }
        guard !kept.isTeacherNote else { throw MergeError.keptIsNote(kept.name) }
        guard (retired.derivedFromLessonID ?? "").trimmed().isEmpty else {
            throw MergeError.drawsFromAnother(retired.name)
        }
        return (retired, kept)
    }

    /// The ledger's Not ready marks, holds and moves on the retired lesson,
    /// moved to the kept one. One already there for the kept lesson isn't
    /// written twice.
    static func ledgerChanges(
        in marks: LibraryCensus.LedgerMarks, from retiredID: String, to keptID: String
    ) -> [LedgerChange] {
        func isRetired(_ lesson: Substring) -> Bool {
            LibraryCensus.normalized(String(lesson)) == LibraryCensus.normalized(retiredID)
        }
        func change(_ place: LedgerPlace, _ entries: [String], rewrite: (String) -> String?) -> LedgerChange? {
            var removed: [String] = []
            var added: [String] = []
            for entry in entries {
                guard let moved = rewrite(entry) else { continue }
                removed.append(entry)
                if !entries.contains(moved), !added.contains(moved) { added.append(moved) }
            }
            return removed.isEmpty ? nil : LedgerChange(place: place, removed: removed, added: added)
        }
        var changes: [LedgerChange] = []
        for (child, entries) in marks.notReady.sorted(by: { $0.key < $1.key }) {
            let moved = change(.notReady(child), entries) { entry in
                let parts = entry.split(separator: "|", maxSplits: 1)
                guard parts.count == 2, isRetired(parts[0]) else { return nil }
                return "\(keptID)|\(parts[1])"
            }
            if let moved { changes.append(moved) }
        }
        let held = change(.held, marks.held) { entry in
            guard let mark = entry.lastIndex(of: "|"), isRetired(entry[entry.index(after: mark)...]) else { return nil }
            return entry[...mark] + keptID
        }
        let postponed = change(.postponed, marks.postponed) { entry in
            guard let hash = entry.firstIndex(of: "#") else { return nil }
            let rest = entry[entry.index(after: hash)...]
            guard let bar = rest.firstIndex(of: "|"), isRetired(rest[..<bar]) else { return nil }
            return entry[...hash] + keptID + rest[bar...]
        }
        changes += [held, postponed].compactMap { $0 }
        return changes
    }

    /// A planned year-plan entry on one twin whose child was given the other
    /// is marked given at the next launch, once the two are one lesson
    /// (`YearPlanEntryRepair`, #21): the census after that launch shows its
    /// state and day changed.
    private static func yearPlanNotes(_ plan: Plan) -> [String] {
        func children(_ rows: [LibraryCensus.Row], _ kind: LibraryCensus.Kind, _ state: String) -> Set<String> {
            Set(rows.filter { $0.kind == kind && $0.state == state }.flatMap(\.childIDs))
        }
        let given = LessonAssignmentState.presented.rawValue
        let crossed = children(plan.moving, .yearPlanEntry, "planned")
            .intersection(children(plan.alreadyOnKept, .plan, given))
            .union(children(plan.alreadyOnKept, .yearPlanEntry, "planned")
                .intersection(children(plan.moving, .plan, given)))
        guard !crossed.isEmpty else { return [] }
        let names = crossed.map { plan.childNames[$0] ?? "a child" }.sorted().joined(separator: ", ")
        return ["\(names): a planned year-plan entry on one twin, and given the other, so the app marks the "
            + "entry given at its next launch, as it does for any lesson given outside the year plan."]
    }
}
