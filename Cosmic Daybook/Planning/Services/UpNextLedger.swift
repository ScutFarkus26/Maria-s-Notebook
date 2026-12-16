//
//  UpNextLedger.swift
//  Cosmic Daybook
//
//  What the Up next trial remembers that the notebook's own records don't
//  hold: each child's strand picks, the lessons marked Big group OK or Not a
//  lesson, Not ready and Not today marks, holds and moves, which plans Up next
//  wrote, Danny's "not given" answers and what a target counts as.
//
//  Kept in iCloud key-value storage (`SyncedPreferencesStore`) under the
//  `UpNext.` prefix, the way `DepartureSkipLedger` keeps its list, so every
//  device sees the same line. Everything is a dated fact or a plain set,
//  never a counter, so planning the same day twice reads the same thing.
//  The strand picks (schema 26) and the Not ready, held, moved, Not given,
//  counts-as and written marks (schema 27) are records too, synced and
//  backed up, when the ledger is given a context (`withRecords(in:)`); see
//  `UpNextLedger+MarkRecords`. The Sample Class keeps its own
//  (`UpNextLedger+SampleClass`). Tests pass `inMemory()`.
//

import Foundation

struct UpNextLedger {
    nonisolated static let keyPrefix = "UpNext."

    let read: (String) -> [String]
    let write: (String, [String]?) -> Void
    /// The children's strand picks as records (`CDStrandPick`, schema 26):
    /// read over the key-value picks, a subject at a time, and written with
    /// them. Nil keeps them in key-value storage alone (`withPickRecords`).
    var picks: PickRecords?
    /// Whether `read` and `write` already keep the marks as records
    /// (`withRecords(in:)`).
    var marksInRecords = false
    /// Whether this is the Sample Class's own ledger (`sampleClass`).
    var isSampleClass = false
    /// Where Up next reads the Merged classes add-on's switch and settings
    /// (`MergedClassesAddOn.resolved`): iCloud key-value storage, or memory
    /// for an in-memory ledger, so a test never reads the real store.
    var addOnStore: UpNextSettingsStore.Backing = .synced

    static var synced: UpNextLedger {
        UpNextLedger(
            read: { key in SyncedPreferencesStore.shared.get(key: key) as? [String] ?? [] },
            write: { key, value in
                SyncedPreferencesStore.shared.set(value, forKey: key)
                // Key-value writes on this device announce nothing else; the
                // student column's cached plan (StudentUpNextCache) listens.
                NotificationCenter.default.post(name: didWrite, object: nil)
            }
        )
    }

    /// Posted after the app's own ledger writes a key on this device.
    nonisolated static let didWrite = Notification.Name("UpNextLedgerDidWrite")

    /// A ledger kept in memory, for tests and previews.
    static func inMemory() -> UpNextLedger {
        final class Box { var values: [String: [String]] = [:] }
        let box = Box()
        var ledger = UpNextLedger(read: { box.values[$0] ?? [] }, write: { box.values[$0] = $1 })
        ledger.addOnStore = .memory()
        return ledger
    }

    // MARK: - Keys

    /// A child's strand picks are kept under this prefix plus her id.
    static let strandsKeyPrefix = keyPrefix + "strands."
    private static func strandsKey(_ childID: String) -> String { strandsKeyPrefix + childID }
    private static let bigGroupKey = keyPrefix + "bigGroup"
    static let notALessonKey = keyPrefix + "notALesson"
    nonisolated static let notReadyKeyPrefix = keyPrefix + "notReady."
    static func notReadyKey(_ childID: String) -> String { notReadyKeyPrefix + childID }
    private static func notTodayKey(_ day: Date) -> String { keyPrefix + "notToday." + dayString(day) }
    nonisolated static let writtenKeyPrefix = keyPrefix + "written."
    private static func writtenKey(_ day: Date) -> String { writtenKeyPrefix + dayString(day) }
    nonisolated static let heldKey = keyPrefix + "held"
    nonisolated static let postponedKey = keyPrefix + "postponed"
    nonisolated static let notGivenKey = keyPrefix + "notGiven"
    private static let returnedKey = keyPrefix + "returned"
    private static let restingKey = keyPrefix + "resting"
    nonisolated static let countsAsKey = keyPrefix + "countsAs"
    nonisolated static let presentAgainKey = keyPrefix + "presentAgain"

    // MARK: - Strands

    /// Danny's picks for the child, by subject: a subject's records when it
    /// has any (`picks`), else its key-value picks. A subject he set to no
    /// strand holds an empty list; one he never set is absent (the loader
    /// then reads the strand of her latest lesson in it this school year).
    func strandPicks(for childID: String) -> [UpNextSubject: [UpNextStrand]] {
        strandPicks(for: childID) { _ in true }
    }

    /// Her picks as the planner follows them: only strands `keeping` keeps
    /// (the ones with lessons in the library). A subject's records that keep
    /// none (every lesson moved away, or another device renamed the strand
    /// and this device's record kept the old name) fall back to its
    /// key-value picks, and those to unset, so the loader reads her latest
    /// lesson's strand rather than nothing next. "No strand" stays.
    func strandPicks(
        for childID: String, keeping: (UpNextStrand) -> Bool
    ) -> [UpNextSubject: [UpNextStrand]] {
        let records = picks?.read(childID) ?? [:]
        let stored = storedStrandPicks(for: childID)
        var result: [UpNextSubject: [UpNextStrand]] = [:]
        for subject in UpNextSubject.allCases {
            for picked in [records[subject], stored[subject]].compactMap({ $0 }) {
                let kept = picked.filter(keeping)
                if picked.isEmpty || !kept.isEmpty {
                    result[subject] = kept
                    break
                }
            }
        }
        // A History strand picked before History was its own subject sits
        // under Biology or Geography: read it as her History pick (nothing
        // stored is rewritten).
        for subject in [UpNextSubject.biology, .geography] {
            let history = (result[subject] ?? []).filter { UpNextSubject.isHistory($0.area) }
            guard !history.isEmpty else { continue }
            result[subject]?.removeAll { UpNextSubject.isHistory($0.area) }
            if result[subject]?.isEmpty == true { result[subject] = nil }
            if result[.history] == nil { result[.history] = history }
        }
        return result
    }

    /// The key-value picks alone, as an older build wrote them.
    private func storedStrandPicks(for childID: String) -> [UpNextSubject: [UpNextStrand]] {
        var picks: [UpNextSubject: [UpNextStrand]] = [:]
        for entry in read(Self.strandsKey(childID)) {
            let parts = entry.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 3, let subject = UpNextSubject(rawValue: parts[0]) else { continue }
            if parts[1].isEmpty {
                picks[subject, default: []] = picks[subject] ?? []
            } else {
                picks[subject, default: []].append(UpNextStrand(area: parts[1], sequence: parts[2]))
            }
        }
        return picks
    }

    /// Sets her strands in a subject; an empty list means "no strand". The
    /// key-value picks are written too, so an older build sees the same.
    func setStrands(_ strands: [UpNextStrand], subject: UpNextSubject, for childID: String) {
        let key = Self.strandsKey(childID)
        var kept = read(key).filter { !$0.hasPrefix(subject.rawValue + "|") }
        if strands.isEmpty {
            kept.append("\(subject.rawValue)||")
        } else {
            kept += strands.map { "\(subject.rawValue)|\($0.area)|\($0.sequence)" }
        }
        write(key, kept)
        picks?.write(strands, subject, childID)
    }

    // MARK: - Lesson marks

    var bigGroupLessons: Set<String> { Set(read(Self.bigGroupKey)) }
    var notALessons: Set<String> { Set(read(Self.notALessonKey)) }

    func setBigGroup(_ on: Bool, lessonID: String) { toggle(lessonID, on: on, key: Self.bigGroupKey) }
    func setNotALesson(_ on: Bool, lessonID: String) { toggle(lessonID, on: on, key: Self.notALessonKey) }

    // MARK: - Not ready, Not today

    /// lesson → the days she was marked Not ready on it.
    func notReady(for childID: String) -> [String: [Date]] {
        var marks: [String: [Date]] = [:]
        for entry in read(Self.notReadyKey(childID)) {
            let parts = entry.split(separator: "|").map(String.init)
            guard parts.count == 2, let day = Self.day(from: parts[1]) else { continue }
            marks[parts[0], default: []].append(day)
        }
        return marks
    }

    func markNotReady(childID: String, lessonID: String, on day: Date) {
        let entry = "\(lessonID)|\(Self.dayString(day))"
        let key = Self.notReadyKey(childID)
        var entries = read(key)
        guard !entries.contains(entry) else { return }
        entries.append(entry)
        write(key, entries)
    }

    /// Forgets her Not ready marks on a lesson (Try again, or given at last).
    func clearNotReady(childID: String, lessonID: String) {
        let key = Self.notReadyKey(childID)
        let entries = read(key)
        let kept = entries.filter { !$0.hasPrefix(lessonID + "|") }
        if kept.count != entries.count { write(key, kept.isEmpty ? nil : kept) }
    }

    // MARK: - Present again

    /// child → lesson → her Present again flag. Entries are
    /// "child|lesson|day|again" or "…|struggling"; the newest day wins.
    func presentAgain() -> [String: [String: UpNextPresentAgain]] {
        var flags: [String: [String: UpNextPresentAgain]] = [:]
        for entry in read(Self.presentAgainKey) {
            let parts = entry.split(separator: "|").map(String.init)
            guard parts.count == 4, let day = Self.day(from: parts[2]) else { continue }
            let flag = UpNextPresentAgain(since: day, struggling: parts[3] == "struggling")
            if let old = flags[parts[0]]?[parts[1]], old.since > day { continue }
            flags[parts[0], default: [:]][parts[1]] = flag
        }
        return flags
    }

    /// Flags (or clears) a lesson to present to her again.
    func setPresentAgain(_ on: Bool, childID: String, lessonID: String, on day: Date, struggling: Bool = false) {
        let key = Self.presentAgainKey
        let entries = read(key)
        var kept = entries.filter { !$0.hasPrefix("\(childID)|\(lessonID)|") }
        if on { kept.append("\(childID)|\(lessonID)|\(Self.dayString(day))|\(struggling ? "struggling" : "again")") }
        if kept != entries { write(key, kept.isEmpty ? nil : kept) }
    }

    func notToday(on day: Date) -> Set<String> { Set(read(Self.notTodayKey(day))) }

    func setNotToday(_ on: Bool, childID: String, on day: Date) {
        toggle(childID, on: on, key: Self.notTodayKey(day))
    }

    private static func sentBackKey(_ day: Date) -> String { keyPrefix + "sentBack." + dayString(day) }

    /// Children whose lesson on `day` was answered "Not given" that day (sent
    /// back to Up next with no day). A top-up that day gives them no lesson:
    /// the Inbox plan it left would otherwise come straight back onto today
    /// (bug hunt 2026-12-15).
    func sentBack(on day: Date) -> Set<String> { Set(read(Self.sentBackKey(day))) }

    func markSentBack(_ childIDs: [String], on day: Date) {
        for child in childIDs { toggle(child.uppercased(), on: true, key: Self.sentBackKey(day)) }
    }

    // MARK: - Holds and moves

    /// "child|lesson" → the day she was first held.
    var heldSince: [String: Date] {
        var held: [String: Date] = [:]
        for entry in read(Self.heldKey) {
            guard let (key, day) = Self.dated(entry) else { continue }
            held[key] = min(held[key] ?? day, day)
        }
        return held
    }

    /// "lesson|children" → the days that group was moved.
    var postponed: [String: [Date]] {
        var moved: [String: [Date]] = [:]
        for entry in read(Self.postponedKey) {
            guard let (key, day) = Self.dated(entry) else { continue }
            moved[key, default: []].append(day)
        }
        return moved
    }

    /// Records the day's holds and moves; a hold keeps its first day.
    func recordHolds(_ keys: [String], postponed moved: [String], on day: Date) {
        let since = heldSince
        let newHolds = keys.filter { since[$0] == nil }.map { "\(Self.dayString(day))#\($0)" }
        if !newHolds.isEmpty { write(Self.heldKey, read(Self.heldKey) + newHolds) }
        let existing = Set(read(Self.postponedKey))
        let newMoves = moved.map { "\(Self.dayString(day))#\($0)" }.filter { !existing.contains($0) }
        if !newMoves.isEmpty { write(Self.postponedKey, read(Self.postponedKey) + newMoves) }
    }

    // MARK: - The morning write

    /// The plans Up next wrote on the day; nil until it has written.
    func written(on day: Date) -> Set<String>? {
        let entries = read(Self.writtenKey(day))
        return entries.isEmpty ? nil : Set(entries.filter { $0 != Self.wroteNothing })
    }

    /// Marks the day written, adding the plans it made to any written
    /// earlier that day (none is still a write), and ends a top-up.
    func setWritten(_ planIDs: [String], on day: Date) {
        let all = Array((written(on: day) ?? []).union(planIDs)).sorted()
        write(Self.writtenKey(day), all.isEmpty ? [Self.wroteNothing] : all)
        write(Self.topUpKey(day), nil)
    }

    /// After Danny answers Given or not? or picks a strand, today is
    /// planned once more for the children it now frees; nobody already on
    /// today's line, and nobody he took off it, gets a second lesson.
    func requestTopUp(on day: Date) { write(Self.topUpKey(day), ["1"]) }

    func topUpRequested(on day: Date) -> Bool { !read(Self.topUpKey(day)).isEmpty }

    private static func topUpKey(_ day: Date) -> String { keyPrefix + "topUp." + dayString(day) }

    private static let wroteNothing = "-"

    // MARK: - Resting a subject

    /// child → subjects resting on `day` ("child|subject|last day").
    func resting(on day: Date) -> [String: Set<UpNextSubject>] {
        var result: [String: Set<UpNextSubject>] = [:]
        for entry in read(Self.restingKey) {
            let parts = entry.split(separator: "|").map(String.init)
            guard parts.count == 3, let subject = UpNextSubject(rawValue: parts[1]),
                  let last = Self.day(from: parts[2]), day <= last else { continue }
            result[parts[0], default: []].insert(subject)
        }
        return result
    }

    /// Rests a child's subject through `last` (after Not ready twice).
    func rest(childID: String, subject: UpNextSubject, through last: Date) {
        let prefix = "\(childID)|\(subject.rawValue)|"
        write(Self.restingKey, read(Self.restingKey).filter { !$0.hasPrefix(prefix) } + [prefix + Self.dayString(last)])
    }

    // MARK: - Answers and targets

    /// Earlier plans Danny said were not given (Up next's old "Given or
    /// not?"; the end-of-day sweep takes the date off instead). Still read.
    var notGivenPlans: Set<String> { Set(read(Self.notGivenKey)) }

    /// Plans Up next made and sent back to the Inbox when nobody was left on
    /// them; only these drafts may be brought back to a day.
    var returnedPlans: Set<String> { Set(read(Self.returnedKey)) }

    func setReturned(_ on: Bool, planID: String) { toggle(planID, on: on, key: Self.returnedKey) }

    /// plan → the subject a History target counts as.
    var countsAs: [String: UpNextSubject] {
        var result: [String: UpNextSubject] = [:]
        for entry in read(Self.countsAsKey) {
            let parts = entry.split(separator: "|").map(String.init)
            if parts.count == 2, let subject = UpNextSubject(rawValue: parts[1]) { result[parts[0]] = subject }
        }
        return result
    }

    func setCountsAs(_ subject: UpNextSubject?, planID: String) {
        var entries = read(Self.countsAsKey).filter { !$0.hasPrefix(planID + "|") }
        if let subject { entries.append("\(planID)|\(subject.rawValue)") }
        write(Self.countsAsKey, entries)
    }

    // MARK: - Helpers

    private func toggle(_ value: String, on: Bool, key: String) {
        var entries = read(key)
        if on, !entries.contains(value) {
            entries.append(value)
            write(key, entries)
        } else if !on, entries.contains(value) {
            entries.removeAll { $0 == value }
            write(key, entries.isEmpty ? nil : entries)
        }
    }

    /// "2026-11-30" in the classroom's calendar.
    nonisolated static func dayString(_ day: Date, calendar: Calendar = AppCalendar.shared) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    nonisolated static func day(from string: String, calendar: Calendar = AppCalendar.shared) -> Date? {
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return nil }
        return calendar.startOfDay(for: date)
    }

    /// "2026-11-30#key" → (key, day).
    private static func dated(_ entry: String) -> (String, Date)? {
        guard let mark = entry.firstIndex(of: "#"), let day = day(from: String(entry[..<mark])) else { return nil }
        return (String(entry[entry.index(after: mark)...]), day)
    }
}
