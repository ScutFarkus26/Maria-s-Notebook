//
//  StrandService.swift
//  Cosmic Daybook
//
//  The one writer of strands (`CDStrand`, schema 26; plan "Library
//  essentials", Step 3). Every write that files a lesson under an area and
//  sub-area keeps its `strandID` in step through `assign`; a rename goes
//  through `rename`, which keeps the strand's id so its place among the
//  area's strands and each child's current Up next strand carry over; and
//  `mergeTwins` folds two records of one strand into one.
//
//  A strand is matched the way `LessonOrder` groups a sub-area: area and
//  name trimmed and case-folded. Its id is stable from that key
//  (`stableID`), so two devices that build strands before they sync make
//  the same record, and the id dedup folds the copies. A strand renamed
//  since keeps the id its old name gave it, so a strand made later under
//  that old name gets a fresh id rather than the renamed one's.
//
//  Nothing here saves; the caller saves with the rest of its change. Every
//  function runs on its context's queue.
//

import CoreData
import Foundation

nonisolated enum StrandService {

    // MARK: - Keys

    /// The key every filing of one strand shares; nil when the area or the
    /// name is empty (a lesson filed under no sub-area has no strand).
    static func key(area: String, name: String) -> String? {
        LessonOrder.subAreaKey(area: area, sequence: name)
    }

    /// The id a strand made for `area` and `name` takes, the same on every
    /// device; nil when either is empty.
    static func stableID(area: String, name: String) -> UUID? {
        guard key(area: area, name: name) != nil else { return nil }
        let folded = [area, name].map { $0.trimmed().folding(options: .caseInsensitive, locale: nil) }
        return UUID(stableFrom: "strand|" + folded.joined(separator: "|"))
    }

    static func key(of strand: CDStrand) -> String? { key(area: strand.area, name: strand.name) }

    /// Which of two records of one strand is kept: the older, to the whole
    /// millisecond as CloudKit keeps it (`DataCleanupService.millisecondKey`),
    /// then the lower id, so every device keeps the same one.
    static func keeperPrecedes(_ lhs: CDStrand, _ rhs: CDStrand) -> Bool {
        let left = DataCleanupService.millisecondKey(lhs.createdAt) ?? .max
        let right = DataCleanupService.millisecondKey(rhs.createdAt) ?? .max
        if left != right { return left < right }
        return (lhs.id?.uuidString ?? "") < (rhs.id?.uuidString ?? "")
    }

    // MARK: - Index

    /// Every strand in a context by key and by id, for many lookups in one
    /// pass (the launch pass, a bulk insert, the Sample Class). Strands made
    /// through it join it.
    final class Index {
        let context: NSManagedObjectContext
        private var byKey: [String: CDStrand] = [:]
        private var byID: [String: CDStrand] = [:]
        private var highestOrder: [String: Int64] = [:]

        init(context: NSManagedObjectContext) {
            self.context = context
            let strands = StrandService.fetchAll(in: context).sorted(by: StrandService.keeperPrecedes)
            for strand in strands { add(strand) }
        }

        private func add(_ strand: CDStrand) {
            if let id = strand.id?.uuidString, byID[id] == nil { byID[id] = strand }
            guard let key = StrandService.key(of: strand) else { return }
            if byKey[key] == nil { byKey[key] = strand }
            let area = StrandService.areaKey(strand.area)
            highestOrder[area] = max(highestOrder[area] ?? strand.orderIndex, strand.orderIndex)
        }

        func strand(id: String?) -> CDStrand? {
            guard let id, !id.isEmpty else { return nil }
            return byID[id.uppercased()] ?? byID[id]
        }

        func strand(area: String, name: String) -> CDStrand? {
            StrandService.key(area: area, name: name).flatMap { byKey[$0] }
        }

        /// The strand for `area` and `name`, made after the area's other
        /// strands when there is none; nil when either is empty.
        func findOrCreate(area: String, name: String, orderIndex: Int64? = nil) -> CDStrand? {
            guard StrandService.key(area: area, name: name) != nil else { return nil }
            if let existing = strand(area: area, name: name) { return existing }
            guard let stable = StrandService.stableID(area: area, name: name) else { return nil }
            let strand = CDStrand(context: context)
            // A renamed strand keeps the id its old name gave it: never take it twice.
            strand.id = byID[stable.uuidString] == nil ? stable : UUID()
            strand.area = area.trimmed()
            strand.name = name.trimmed()
            let areaKey = StrandService.areaKey(area)
            strand.orderIndex = orderIndex ?? highestOrder[areaKey].map { $0 + 1 } ?? 0
            add(strand)
            return strand
        }

        /// The area's strands, in their order.
        func strands(inArea area: String) -> [CDStrand] {
            let wanted = StrandService.areaKey(area)
            return byKey.values
                .filter { StrandService.areaKey($0.area) == wanted }
                .sorted(by: StrandService.orderPrecedes)
        }
    }

    // MARK: - Reading

    /// Every strand in the context, pending inserts included.
    static func fetchAll(in context: NSManagedObjectContext) -> [CDStrand] {
        context.safeFetch(CDFetchRequest(CDStrand.self)).filter { !$0.isDeleted }
    }

    static func strand(id: String?, in context: NSManagedObjectContext) -> CDStrand? {
        guard let id, let uuid = UUID(uuidString: id) else { return nil }
        let request = CDFetchRequest(CDStrand.self)
        request.predicate = NSPredicate(format: "id == %@", uuid as CVarArg)
        return context.safeFetch(request).filter { !$0.isDeleted }.sorted(by: keeperPrecedes).first
    }

    /// The area's strand names in their order; nil when the area has no
    /// strand records yet (the order then comes from iCloud key-value
    /// storage, `FilterOrderStore`).
    static func orderedNames(inArea area: String, in context: NSManagedObjectContext) -> [String]? {
        let trimmed = area.trimmed()
        guard !trimmed.isEmpty else { return nil }
        let request = CDFetchRequest(CDStrand.self)
        request.predicate = NSPredicate(format: "area =[c] %@", trimmed)
        let strands = context.safeFetch(request).filter { !$0.isDeleted && key(of: $0) != nil }
        guard !strands.isEmpty else { return nil }
        var seen = Set<String>()
        return strands.sorted(by: orderPrecedes).compactMap { strand in
            guard let key = key(of: strand), seen.insert(key).inserted else { return nil }
            return strand.name
        }
    }

    /// By place, then name, then id.
    static func orderPrecedes(_ lhs: CDStrand, _ rhs: CDStrand) -> Bool {
        if lhs.orderIndex != rhs.orderIndex { return lhs.orderIndex < rhs.orderIndex }
        let byName = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
        if byName != .orderedSame { return byName == .orderedAscending }
        return (lhs.id?.uuidString ?? "") < (rhs.id?.uuidString ?? "")
    }

    static func areaKey(_ area: String) -> String {
        area.trimmed().folding(options: .caseInsensitive, locale: nil)
    }

    // MARK: - Filing a lesson

    /// Points `lesson.strandID` at the strand its area and sequence name,
    /// making the strand when there is none, or clears it for a lesson filed
    /// under no sub-area. Writes only what changes. Returns the strand.
    @discardableResult
    static func assign(_ lesson: CDLesson, index: Index? = nil) -> CDStrand? {
        guard let context = lesson.managedObjectContext, !lesson.isDeleted else { return nil }
        guard let wanted = key(area: lesson.area, name: lesson.sequence) else {
            if lesson.strandID != nil { lesson.strandID = nil }
            return nil
        }
        let index = index ?? Index(context: context)
        if let current = index.strand(id: lesson.strandID), key(of: current) == wanted { return current }
        guard let strand = index.findOrCreate(area: lesson.area, name: lesson.sequence),
              let id = strand.id?.uuidString else { return nil }
        if lesson.strandID != id { lesson.strandID = id }
        return strand
    }

    /// Deletes the strands made since the last save that no lesson names any
    /// more, so an edit put back after a failed save leaves no empty strand
    /// for the next save to keep.
    static func dropUnsavedOrphans(in context: NSManagedObjectContext) {
        for strand in context.insertedObjects.compactMap({ $0 as? CDStrand }) {
            guard let id = strand.id?.uuidString else { continue }
            let request = CDFetchRequest(CDLesson.self)
            request.predicate = NSPredicate(format: "strandID == %@", id)
            request.fetchLimit = 1
            if context.safeFetch(request).isEmpty { context.delete(strand) }
        }
    }

    // MARK: - Renaming

    enum RenameError: LocalizedError, Equatable {
        case emptyName
        /// Another strand in the area already has the name.
        case nameTaken(String)
        /// The strand merged-away lessons are kept in (`LessonRetirement`):
        /// renaming it, or another strand to its name, would show or hide lessons.
        case reserved

        var errorDescription: String? {
            switch self {
            case .emptyName: "A strand needs a name."
            case .nameTaken(let name): "\(name) is already a strand in this area. Choose a different name."
            case .reserved: "That name is kept for lessons merged into others. Choose a different name."
            }
        }
    }

    /// Renames `strand` and every lesson filed under it, keeping the strand's
    /// id, so its place among the area's strands and each child's current Up
    /// next strand carry over. A lesson is filed under the strand by its area
    /// and sub-area text, which every build writes, not by its `strandID`,
    /// which only this one keeps: a lesson filed under the old name moves
    /// with or without the link (an older build's), and one still linked
    /// here but filed elsewhere since (moved by an older build, or merged
    /// away into "Retired (merged)") stays where it is filed and only its
    /// link follows (`assign`). The sub-area's practice and confirmation
    /// settings follow. A name the area already has, as a strand or as
    /// lessons' sub-area text alone, is refused. Returns how many lessons
    /// were rewritten.
    @discardableResult
    static func rename(
        _ strand: CDStrand, to newName: String, now: Date = Date()
    ) throws(RenameError) -> Int {
        guard let context = strand.managedObjectContext, let id = strand.id?.uuidString else { return 0 }
        let name = newName.trimmed()
        guard let newKey = key(area: strand.area, name: name) else { throw .emptyName }
        if LessonRetirement.isRetiredSequence(name) || LessonRetirement.isRetiredSequence(strand.name) {
            throw .reserved
        }
        let oldKey = key(of: strand)
        let inArea = lessons(inArea: strand.area, in: context)
        if newKey != oldKey { try refuseTaken(newKey, besides: strand, lessons: inArea) }

        let index = Index(context: context)
        for lesson in linkedElsewhere(to: id, oldKey: oldKey, in: context) {
            assign(lesson, index: index)
        }
        strand.name = name
        strand.modifiedAt = now
        var rewritten = 0
        for lesson in inArea where key(area: lesson.area, name: lesson.sequence) == oldKey {
            if lesson.sequence != name { lesson.sequence = name; rewritten += 1 }
            if lesson.strandID != id { lesson.strandID = id }
        }
        let request = CDFetchRequest(CDLessonSequenceSettings.self)
        request.predicate = NSPredicate(format: "area CONTAINS[c] %@", strand.area.trimmed())
        for settings in context.safeFetch(request) where key(area: settings.area, name: settings.sequence) == oldKey {
            settings.sequence = name
            settings.modifiedAt = now
        }
        return rewritten
    }

    /// Throws when another strand has `key`, or lessons name it as their
    /// sub-area with no strand yet (an older build's, or a restore's before
    /// the launch pass): the rename would join the two.
    private static func refuseTaken(
        _ key: String, besides strand: CDStrand, lessons: [CDLesson]
    ) throws(RenameError) {
        guard let context = strand.managedObjectContext else { return }
        if let taken = fetchAll(in: context).first(where: { $0 !== strand && self.key(of: $0) == key }) {
            throw .nameTaken(taken.name)
        }
        if let filed = lessons.first(where: { self.key(area: $0.area, name: $0.sequence) == key }) {
            throw .nameTaken(filed.sequence.trimmed())
        }
    }

    /// The lessons filed under `area`, however its spacing and capitals are
    /// spelled.
    private static func lessons(inArea area: String, in context: NSManagedObjectContext) -> [CDLesson] {
        let wanted = areaKey(area)
        let request = CDFetchRequest(CDLesson.self)
        request.predicate = NSPredicate(format: "area CONTAINS[c] %@", area.trimmed())
        return context.safeFetch(request).filter { !$0.isDeleted && areaKey($0.area) == wanted }
    }

    /// Lessons linked to strand `id` whose area and sub-area text name
    /// another strand, or none.
    private static func linkedElsewhere(
        to id: String, oldKey: String?, in context: NSManagedObjectContext
    ) -> [CDLesson] {
        let request = CDFetchRequest(CDLesson.self)
        request.predicate = NSPredicate(format: "strandID ==[c] %@", id)
        return context.safeFetch(request).filter {
            !$0.isDeleted && key(area: $0.area, name: $0.sequence) != oldKey
        }
    }

    // MARK: - Twins

    /// Folds every pair of strand records with one key (one name in one
    /// area, two ids) into the one `keeperPrecedes` keeps: lessons, picks
    /// and "needs first" links move to it, its switches take the other's
    /// (`fold`), and the other is deleted. Runs in the launch pass, after
    /// every import and after a restore. Never the reserved strand
    /// merged-away lessons are kept in (`LessonRetirement`): a merge's undo
    /// list names its id, and its twins hide the same lessons. `mayFold` can
    /// leave a group for a later pass (the duplicate cleanup waits until
    /// every copy is in iCloud, `DedupSyncState.mayFoldNameGroup`). Doesn't
    /// save. Returns how many were folded.
    @discardableResult
    static func mergeTwins(
        in context: NSManagedObjectContext, mayFold: ([CDStrand]) -> Bool = { _ in true }
    ) -> Int {
        let groups = Dictionary(grouping: fetchAll(in: context).filter { key(of: $0) != nil }) { key(of: $0) ?? "" }
        var folded = 0
        for twins in groups.values where twins.count > 1 {
            // Two copies of one record are the id cleanup's to fold first.
            let ids = twins.compactMap(\.id)
            guard Set(ids).count == ids.count, !twins.contains(where: { LessonRetirement.isRetiredSequence($0.name) }),
                  mayFold(twins) else { continue }
            let ordered = twins.sorted(by: keeperPrecedes)
            guard let keeper = ordered.first, let keeperID = keeper.id?.uuidString else { continue }
            for twin in ordered.dropFirst() {
                fold(twin, into: keeper)
                if let twinID = twin.id?.uuidString, twinID != keeperID {
                    repoint(from: twinID, to: keeperID, in: context)
                }
                context.delete(twin)
                folded += 1
            }
        }
        return folded
    }

    /// The kept copy takes the other's switches: whole class for now on
    /// either stays on, and a mode or "needs first" it lacks is filled in.
    static func fold(_ duplicate: CDStrand, into canonical: CDStrand) {
        if duplicate.wholeClassForNow, !canonical.wholeClassForNow { canonical.wholeClassForNow = true }
        if canonical.upNextModeRaw == nil, let mode = duplicate.upNextModeRaw { canonical.upNextModeRaw = mode }
        if canonical.needsStrandID == nil, let needs = duplicate.needsStrandID, needs != canonical.id?.uuidString {
            canonical.needsStrandID = needs
        }
        if let earlier = duplicate.createdAt, earlier < (canonical.createdAt ?? .distantFuture) {
            canonical.createdAt = earlier
        }
    }

    /// Everything that names strand `old` by id, moved to `new`. A child
    /// with a pick of both keeps the one written later (`StrandPickStore`'s
    /// stamp), so her newest set of picks keeps the strand. A moved pick
    /// keeps its stamp: it is still the write it was.
    private static func repoint(from old: String, to new: String, in context: NSManagedObjectContext) {
        let lessons = CDFetchRequest(CDLesson.self)
        lessons.predicate = NSPredicate(format: "strandID == %@", old)
        for lesson in context.safeFetch(lessons) { lesson.strandID = new }

        let picks = CDFetchRequest(CDStrandPick.self)
        picks.predicate = NSPredicate(format: "strandID == %@ OR strandID == %@", old, new)
        let all = context.safeFetch(picks).filter { !$0.isDeleted }
        func slot(_ pick: CDStrandPick) -> String { "\(pick.studentID.uppercased())|\(pick.subjectRaw)" }
        var onNew = Dictionary(all.filter { $0.strandID == new }.map { (slot($0), $0) }) { first, _ in first }
        for pick in all where pick.strandID == old {
            guard let other = onNew[slot(pick)] else {
                pick.strandID = new
                continue
            }
            if StrandPickStore.stampKey(pick) > StrandPickStore.stampKey(other) {
                pick.strandID = new
                context.delete(other)
                onNew[slot(pick)] = pick
            } else {
                context.delete(pick)
            }
        }

        let needing = CDFetchRequest(CDStrand.self)
        needing.predicate = NSPredicate(format: "needsStrandID == %@", old)
        for strand in context.safeFetch(needing) { strand.needsStrandID = new }
    }
}
