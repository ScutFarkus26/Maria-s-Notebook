//
//  StrandRecordsPass.swift
//  Cosmic Daybook
//
//  The one-time launch pass of schema 26 (plan "Library essentials",
//  Step 3) that turns what the library and the Up next trial kept elsewhere
//  into records: a `CDStrand` for every area and sub-area lessons are filed
//  under, in the area's order; each lesson's `strandID`; the children's
//  strand picks as `CDStrandPick`; lessons marked Not a lesson as
//  `isTeacherNote`; and a lesson's old `parshaKey` outside the Parsha area as
//  a `CDParshaConnection`.
//
//  It reads iCloud key-value storage (`FilterOrderStore`'s sub-area orders,
//  `UpNextLedger`'s picks and marks) through `Seeds`, captured on the main
//  actor before the background launch pass, and never writes or deletes a
//  key: older builds keep reading them, and a record-less area or child
//  falls back to them. Every id it makes is stable from what it stands for,
//  so two devices running it before they sync make the same records, and
//  the dedup folds the copies. Running it twice changes nothing the second
//  time. It deletes nothing but a strand's twin (`StrandService.mergeTwins`).
//

import CoreData
import Foundation
import OSLog

nonisolated enum StrandRecordsPass {
    private static let logger = Logger.migration

    /// What the pass reads from iCloud key-value storage.
    nonisolated struct Seeds: Sendable, Equatable {
        /// Area (as `FilterOrderStore` keys it: trimmed, lower-cased) → its
        /// sub-areas in Danny's order, "Ungrouped" holding the unfiled band's place.
        var orders: [String: [String]] = [:]
        /// Child id → her picks, as `UpNextLedger` writes them ("subject|area|sub-area").
        var picks: [String: [String]] = [:]
        /// Lessons marked Not a lesson.
        var notALessons: Set<String> = []
    }

    /// What one run made.
    nonisolated struct Outcome: Sendable, Equatable {
        var strandsMade = 0
        var lessonsLinked = 0
        var picksMade = 0
        var notesMarked = 0
        var connectionsMade = 0
        var twinsFolded = 0

        var changedAnything: Bool { self != Outcome() }
    }

    // MARK: - Running

    /// Makes what is missing. Never saves.
    @discardableResult
    static func run(using context: NSManagedObjectContext, seeds: Seeds, now: Date = Date()) -> Outcome {
        var outcome = Outcome()
        let lessons = context.safeFetch(CDFetchRequest(CDLesson.self))
            .filter { !$0.isDeleted }
            .sorted { ($0.id?.uuidString ?? "") < ($1.id?.uuidString ?? "") }
        let index = StrandService.Index(context: context)
        outcome.strandsMade = makeStrands(for: lessons, orders: seeds.orders, index: index)
        for lesson in lessons {
            let before = lesson.strandID
            StrandService.assign(lesson, index: index)
            if lesson.strandID != before { outcome.lessonsLinked += 1 }
        }
        outcome.picksMade = makePicks(seeds.picks, index: index, in: context, now: now)
        outcome.notesMarked = markNotes(seeds.notALessons, lessons: lessons)
        outcome.connectionsMade = makeConnections(for: lessons, in: context, now: now)
        outcome.twinsFolded = StrandService.mergeTwins(in: context)
        // The strands this pass makes are copies of what another device may
        // already have made and renamed since: left unstamped, they never win
        // the name fold (`DataCleanupService.mergeStrand`) over a real rename.
        for case let strand as CDStrand in context.insertedObjects { strand.modifiedAt = nil }
        return outcome
    }

    /// `run`, then a save, once per device outside the first download from
    /// iCloud (lessons still on their way down would get strands of their
    /// own) and while nothing else is unsaved. The done flag
    /// (`UserDefaultsKeys.strandRecordsDone`) is set only after the save; a
    /// restore and Re-download clear it, so the pass looks again. Returns
    /// what it made, or nil when it didn't run or couldn't save.
    @discardableResult
    static func runIfDue(
        using context: NSManagedObjectContext,
        seeds: Seeds?,
        firstDownloadPending: Bool,
        defaults: UserDefaults = .standard
    ) -> Outcome? {
        guard let seeds, isDue(firstDownloadPending: firstDownloadPending, defaults: defaults),
              !context.hasChanges else { return nil }
        let outcome = run(using: context, seeds: seeds)
        guard !context.hasChanges || context.safeSave() else {
            context.rollback()
            return nil
        }
        defaults.set(true, forKey: UserDefaultsKeys.strandRecordsDone)
        if outcome.changedAnything {
            logger.notice("""
                Strand records: \(outcome.strandsMade, privacy: .public) strands, \
                \(outcome.lessonsLinked, privacy: .public) lessons linked, \
                \(outcome.picksMade, privacy: .public) picks, \(outcome.notesMarked, privacy: .public) notes, \
                \(outcome.connectionsMade, privacy: .public) parsha connections, \
                \(outcome.twinsFolded, privacy: .public) twins folded
                """)
        }
        return outcome
    }

    static func isDue(firstDownloadPending: Bool, defaults: UserDefaults = .standard) -> Bool {
        !firstDownloadPending && !defaults.bool(forKey: UserDefaultsKeys.strandRecordsDone)
    }

    // MARK: - Strands

    /// A strand for every area and sub-area the lessons are filed under. An
    /// area with no strand yet takes Danny's stored order: each strand's
    /// place is its slot in that list (the unfiled band's slot left free, so
    /// it keeps its place), the rest after it by name. In an area that has
    /// strands already, a new one goes last.
    private static func makeStrands(
        for lessons: [CDLesson], orders: [String: [String]], index: StrandService.Index
    ) -> Int {
        var made = 0
        for filed in filedSubAreas(lessons) {
            let missing = filed.names.filter { index.strand(area: filed.area, name: $0) == nil }
            guard !missing.isEmpty else { continue }
            let hadStrands = !index.strands(inArea: filed.area).isEmpty
            let stored = orders[filed.area.normalizedForComparison()] ?? []
            for (name, place) in places(of: missing, area: filed.area, stored: stored)
            where index.findOrCreate(area: filed.area, name: name, orderIndex: hadStrands ? nil : place) != nil {
                made += 1
            }
        }
        return made
    }

    /// Each area lessons are filed under, as first spelled (lessons by id),
    /// with its sub-area names, one spelling each.
    private static func filedSubAreas(_ lessons: [CDLesson]) -> [(area: String, names: [String])] {
        var areas: [String: (area: String, names: [String])] = [:]
        var seen = Set<String>()
        for lesson in lessons {
            guard let key = StrandService.key(area: lesson.area, name: lesson.sequence),
                  seen.insert(key).inserted else { continue }
            let areaKey = StrandService.areaKey(lesson.area)
            areas[areaKey, default: (lesson.area.trimmed(), [])].names.append(lesson.sequence.trimmed())
        }
        return areas.sorted { $0.key < $1.key }.map(\.value)
    }

    /// `names` in the stored order, each with its place: its slot in `stored`,
    /// or after the list, by name, when it isn't there.
    private static func places(of names: [String], area: String, stored: [String]) -> [(String, Int64)] {
        var slots: [String: Int64] = [:]
        for (slot, name) in stored.enumerated() {
            guard let key = StrandService.key(area: area, name: name), slots[key] == nil else { continue }
            slots[key] = Int64(slot)
        }
        let slotted = names.compactMap { name in
            StrandService.key(area: area, name: name).flatMap { slots[$0] }.map { (name, $0) }
        }.sorted { $0.1 < $1.1 }
        let unslotted = names
            .filter { name in StrandService.key(area: area, name: name).flatMap { slots[$0] } == nil }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        let after = Int64(stored.count)
        return slotted + unslotted.enumerated().map { ($0.element, after + Int64($0.offset)) }
    }

    // MARK: - Picks

    /// The key-value picks of every child and subject with no record yet.
    private static func makePicks(
        _ seeded: [String: [String]], index: StrandService.Index, in context: NSManagedObjectContext, now: Date
    ) -> Int {
        let existing = StrandPickStore.allPicks(in: context)
        var made = 0
        for (child, entries) in seeded.sorted(by: { $0.key < $1.key }) where !child.isEmpty {
            var bySubject: [UpNextSubject: [String]] = [:]
            for entry in entries {
                let parts = entry.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
                guard parts.count == 3, let subject = UpNextSubject(rawValue: parts[0]) else { continue }
                var ids = bySubject[subject] ?? []
                if !parts[1].isEmpty,
                   let strand = index.findOrCreate(area: parts[1], name: parts[2]),
                   let id = strand.id?.uuidString, !ids.contains(id) {
                    ids.append(id)
                }
                bySubject[subject] = ids
            }
            for (subject, ids) in bySubject.sorted(by: { $0.key < $1.key })
            where existing[child.uppercased()]?[subject] == nil {
                // Unstamped: a set Danny makes, here or on a device whose
                // records haven't arrived yet, wins over this copy.
                StrandPickStore.set(
                    strandIDs: ids, subject: subject, studentID: child, in: context, now: now, stamped: false
                )
                made += max(ids.count, 1)
            }
        }
        return made
    }

    // MARK: - Notes for you

    /// Lessons marked Not a lesson become notes for the guide. Never unmarks.
    private static func markNotes(_ marked: Set<String>, lessons: [CDLesson]) -> Int {
        guard !marked.isEmpty else { return 0 }
        let wanted = Set(marked.map { $0.uppercased() })
        var count = 0
        for lesson in lessons where !lesson.isTeacherNote {
            guard let id = lesson.id?.uuidString, wanted.contains(id.uppercased()) else { continue }
            lesson.isTeacherNote = true
            count += 1
        }
        return count
    }

    // MARK: - Parsha connections

    /// A lesson outside the Parsha area tied to a parsha by its old key gets
    /// the same tie as a connection, once. Its key stays.
    private static func makeConnections(
        for lessons: [CDLesson], in context: NSManagedObjectContext, now: Date
    ) -> Int {
        var made = 0
        for lesson in lessons {
            guard let key = lesson.parshaKey?.trimmed(), !key.isEmpty, let lessonID = lesson.id,
                  !DaysSinceLastLesson.isParsha(area: lesson.area, sequence: lesson.sequence) else { continue }
            let connections = (lesson.parshaConnections as? Set<CDParshaConnection>) ?? []
            guard !connections.contains(where: { !$0.isDeleted && $0.key.caseInsensitiveCompare(key) == .orderedSame })
            else { continue }
            let id = UUID(stableFrom: "parshaConnection|\(lessonID.uuidString)|\(key.lowercased())")
            let connection = context.object(CDParshaConnection.self, id: id) ?? CDParshaConnection(context: context)
            connection.id = id
            connection.key = key
            connection.kind = CDParshaConnection.Kind.parsha.rawValue
            connection.createdAt = connection.createdAt ?? now
            connection.modifiedAt = now
            connection.lesson = lesson
            made += 1
        }
        return made
    }
}

extension StrandRecordsPass.Seeds {
    /// What iCloud key-value storage holds now: every area's sub-area order,
    /// every child's strand picks and the Not a lesson marks.
    @MainActor
    static func current(store: SyncedPreferencesStore = .shared) -> Self {
        var seeds = Self()
        let orderPrefix = FilterOrderStore.sequenceOrderKeyPrefix
        for key in store.storedKeys(withPrefix: orderPrefix) {
            seeds.orders[String(key.dropFirst(orderPrefix.count))] = store.get(key: key) as? [String] ?? []
        }
        let picksPrefix = UpNextLedger.strandsKeyPrefix
        for key in store.storedKeys(withPrefix: picksPrefix) {
            seeds.picks[String(key.dropFirst(picksPrefix.count))] = store.get(key: key) as? [String] ?? []
        }
        seeds.notALessons = UpNextLedger.synced.notALessons
        return seeds
    }
}
