//
//  UpNextLedger+RunningList.swift
//  Cosmic Daybook
//
//  What Up next's running list remembers (plan "Up next running list",
//  Storage): the day's start and clean-up, lesson lengths, the list's order
//  and pins, when a lesson was started, groups moved off a day, and Danny's
//  notes for Claude. All of it lives in the ledger's keys, kept as records
//  (`CDUpNextMark`, schema 27, synced and backed up) and in key-value storage,
//  so no schema change.
//
//  A mark's entry is its own identity and a cleared one leaves a tombstone, so
//  a fact with one value at a time (a day's start, a lesson's length, the
//  order, a start time) is kept as entries that carry a stamp: the newest live
//  entry for its scope wins, and a write clears every other entry of that
//  scope (`stamped`, `setStamped`). Two devices writing at once leave two live
//  entries for a moment; both read the same newest one.
//

import Foundation

extension UpNextLedger {

    // MARK: - Keys

    nonisolated static let dayTimesKey = keyPrefix + "dayTimes"
    nonisolated static let lengthsKey = keyPrefix + "lengths"
    nonisolated static let listOrderKey = keyPrefix + "listOrder"
    nonisolated static let pinsKey = keyPrefix + "pins"
    nonisolated static let startedKey = keyPrefix + "started"
    nonisolated static let movedKey = keyPrefix + "moved"
    nonisolated static let notesKey = keyPrefix + "notes"

    /// The running list's keys, all kept as records.
    nonisolated static var runningListKeys: Set<String> {
        [dayTimesKey, lengthsKey, listOrderKey, pinsKey, startedKey, movedKey, notesKey]
    }

    /// The scope that stands for every day (the standing day times) or every
    /// lesson (the standing length).
    nonisolated static let everyScope = "*"

    // MARK: - Stamped values

    /// One stamped entry: "stamp|scope|value".
    nonisolated struct Stamped: Sendable, Equatable {
        let stamp: Int64
        let scope: String
        let value: String

        var entry: String { "\(stamp)|\(scope)|\(value)" }

        init(stamp: Int64, scope: String, value: String) {
            self.stamp = stamp
            self.scope = scope
            self.value = value
        }

        init?(_ entry: String) {
            let parts = entry.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 3, let stamp = Int64(parts[0]), !parts[1].isEmpty else { return nil }
            self.init(stamp: stamp, scope: parts[1], value: parts[2])
        }

        /// Newer wins; at the same stamp, the larger entry, so every device picks the same.
        func wins(over other: Stamped) -> Bool {
            stamp != other.stamp ? stamp > other.stamp : entry > other.entry
        }
    }

    /// The milliseconds a stamp counts.
    nonisolated static func stamp(_ date: Date) -> Int64 { Int64((date.timeIntervalSince1970 * 1000).rounded()) }

    /// The winning value of each scope under `key`.
    func stamped(_ key: String) -> [String: Stamped] {
        var result: [String: Stamped] = [:]
        for entry in read(key) {
            guard let value = Stamped(entry) else { continue }
            if let current = result[value.scope], !value.wins(over: current) { continue }
            result[value.scope] = value
        }
        return result
    }

    /// Sets `scope`'s value under `key` (nil clears it), clearing every other
    /// entry of that scope. `alsoClear` drops other scopes in the same write
    /// (days gone by).
    func setStamped(
        _ value: String?, scope: String, key: String, now: Date = Date(), alsoClear: (String) -> Bool = { _ in false }
    ) {
        let kept = read(key).filter { entry in
            guard let stamped = Stamped(entry) else { return false }
            return stamped.scope != scope && !alsoClear(stamped.scope)
        }
        let added = value.map { [Stamped(stamp: Self.stamp(now), scope: scope, value: $0).entry] } ?? []
        let next = kept + added
        write(key, next.isEmpty ? nil : next)
    }

    // MARK: - Day times

    /// A day's start and clean-up, in minutes after midnight.
    nonisolated struct DayTimes: Sendable, Equatable {
        var start: Int
        var cleanUp: Int

        /// Danny's day (2026-12-10): lessons from 8:45, none starts after 3:15.
        static let standard = DayTimes(start: 8 * 60 + 45, cleanUp: 15 * 60 + 15)

        var value: String { "\(start)|\(cleanUp)" }

        init(start: Int, cleanUp: Int) {
            self.start = start
            self.cleanUp = cleanUp
        }

        init?(value: String) {
            let parts = value.split(separator: "|").compactMap { Int($0) }
            guard parts.count == 2, (0..<1440).contains(parts[0]), (0..<1440).contains(parts[1]) else { return nil }
            self.init(start: parts[0], cleanUp: parts[1])
        }
    }

    /// The standing day: Settings › Schedules.
    var standardDayTimes: DayTimes {
        stamped(Self.dayTimesKey)[Self.everyScope].flatMap { DayTimes(value: $0.value) } ?? .standard
    }

    func setStandardDayTimes(_ times: DayTimes, now: Date = Date()) {
        setStamped(times.value, scope: Self.everyScope, key: Self.dayTimesKey, now: now)
    }

    /// One day's times: a change for that day (from Claude, "start at 9
    /// today"), else the standing day.
    func dayTimes(on day: Date) -> DayTimes {
        let all = stamped(Self.dayTimesKey)
        return all[Self.dayString(day)].flatMap { DayTimes(value: $0.value) }
            ?? all[Self.everyScope].flatMap { DayTimes(value: $0.value) }
            ?? .standard
    }

    /// Whether `day` has times of its own.
    func hasDayChange(on day: Date) -> Bool { stamped(Self.dayTimesKey)[Self.dayString(day)] != nil }

    /// Sets one day's times (nil goes back to the standing day), and forgets
    /// the changes of days before `today`.
    func setDayTimes(_ times: DayTimes?, on day: Date, today: Date, now: Date = Date()) {
        let todayString = Self.dayString(today)
        setStamped(times?.value, scope: Self.dayString(day), key: Self.dayTimesKey, now: now) { scope in
            scope != Self.everyScope && scope < todayString
        }
    }

    // MARK: - Lesson lengths

    /// The length a lesson takes when nothing is set (Danny: 30 minutes).
    nonisolated static let standardLength = 30

    /// The standing length (Settings › Schedules).
    var standardLength: Int {
        stamped(Self.lengthsKey)[Self.everyScope].flatMap { Int($0.value) }.map(Self.clampLength)
            ?? Self.standardLength
    }

    /// lesson ID (upper-cased) → its length, where one is set.
    var lessonLengths: [String: Int] {
        var result: [String: Int] = [:]
        for (scope, value) in stamped(Self.lengthsKey) where scope != Self.everyScope {
            if let minutes = Int(value.value) { result[scope] = Self.clampLength(minutes) }
        }
        return result
    }

    func length(ofLesson lessonID: String) -> Int {
        lessonLengths[lessonID.uppercased()] ?? standardLength
    }

    /// Sets a lesson's length (nil goes back to the standing length).
    func setLength(_ minutes: Int?, lessonID: String, now: Date = Date()) {
        setStamped(
            minutes.map { String(Self.clampLength($0)) }, scope: lessonID.uppercased(), key: Self.lengthsKey, now: now
        )
    }

    func setStandardLength(_ minutes: Int, now: Date = Date()) {
        setStamped(String(Self.clampLength(minutes)), scope: Self.everyScope, key: Self.lengthsKey, now: now)
    }

    nonisolated static func clampLength(_ minutes: Int) -> Int { min(max(minutes, 5), 180) }

    // MARK: - Order and pins

    private static let orderScope = "order"

    /// The order Danny or Claude last set, as tokens, first to last.
    var listOrder: [UpNextToken] {
        guard let value = stamped(Self.listOrderKey)[Self.orderScope]?.value, !value.isEmpty else { return [] }
        return value.split(separator: ";").compactMap { UpNextToken(String($0)) }
    }

    func setListOrder(_ tokens: [UpNextToken], now: Date = Date()) {
        setStamped(tokens.map(\.text).joined(separator: ";"), scope: Self.orderScope, key: Self.listOrderKey, now: now)
    }

    /// The pinned lessons: each keeps its place when the list is reordered.
    var pins: [UpNextToken] { read(Self.pinsKey).compactMap(UpNextToken.init) }

    func setPinned(_ isOn: Bool, _ token: UpNextToken) {
        var entries = read(Self.pinsKey).filter { UpNextToken($0)?.sameLesson(as: token) != true }
        if isOn { entries.append(token.text) }
        write(Self.pinsKey, entries.isEmpty ? nil : entries)
    }

    // MARK: - Started

    /// plan ID (upper-cased) → when it was started.
    var started: [String: Date] {
        stamped(Self.startedKey).compactMapValues { value in
            Double(value.value).map { Date(timeIntervalSince1970: $0) }
        }
    }

    /// Marks a planned lesson started (nil is Undo Start), and forgets starts
    /// older than a week.
    func setStarted(_ date: Date?, planID: String, now: Date = Date()) {
        let old = now.addingTimeInterval(-7 * 24 * 3600).timeIntervalSince1970
        let current = stamped(Self.startedKey)
        setStamped(
            date.map { String(Int64($0.timeIntervalSince1970)) }, scope: planID.uppercased(), key: Self.startedKey,
            now: now
        ) { scope in
            (current[scope].flatMap { Double($0.value) } ?? .infinity) < old
        }
    }

    // MARK: - Moved off a day

    /// The groups moved off `day` at Start ("Move the group to tomorrow").
    func moved(on day: Date) -> [UpNextToken] {
        let prefix = Self.dayString(day) + "|"
        return read(Self.movedKey).filter { $0.hasPrefix(prefix) }
            .compactMap { UpNextToken(String($0.dropFirst(prefix.count))) }
    }

    /// Every day each token was moved off: day → tokens.
    var movedByDay: [Date: [UpNextToken]] {
        var result: [Date: [UpNextToken]] = [:]
        for entry in read(Self.movedKey) {
            let parts = entry.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2, let day = Self.day(from: parts[0]), let token = UpNextToken(parts[1]) else {
                continue
            }
            result[day, default: []].append(token)
        }
        return result
    }

    /// Moves a group off a day (or back), forgetting days before `today`.
    func setMoved(_ isOn: Bool, _ token: UpNextToken, off day: Date, today: Date) {
        let dayText = Self.dayString(day)
        let todayText = Self.dayString(today)
        var entries = read(Self.movedKey).filter { entry in
            let parts = entry.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2, parts[0] >= todayText, let other = UpNextToken(parts[1]) else { return false }
            return !(parts[0] == dayText && other.sameLesson(as: token))
        }
        if isOn { entries.append(dayText + "|" + token.text) }
        write(Self.movedKey, entries.isEmpty ? nil : entries)
    }

    // MARK: - Notes for Claude

    var notesForClaude: [UpNextNote] {
        read(Self.notesKey).compactMap(UpNextNote.init(entry:)).sorted { ($0.added, $0.id) < ($1.added, $1.id) }
    }

    func addNote(_ note: UpNextNote) {
        write(Self.notesKey, read(Self.notesKey) + [note.entry])
    }

    /// Deletes a note; returns whether it was there.
    @discardableResult
    func removeNote(id: String) -> Bool {
        let entries = read(Self.notesKey)
        let kept = entries.filter { UpNextNote(entry: $0)?.id.caseInsensitiveCompare(id) != .orderedSame }
        guard kept.count != entries.count else { return false }
        write(Self.notesKey, kept.isEmpty ? nil : kept)
        return true
    }
}

// MARK: - Notes for Claude

/// One of Danny's notes for Claude ("Dalia should finish her Geometry strand
/// in two weeks"): added in chat, read on the Up next page and in Settings ›
/// Up next, deleted there or by Claude. A note past its end date still
/// shows, marked ended, until it is deleted.
nonisolated struct UpNextNote: Sendable, Hashable, Identifiable {
    let id: String
    let added: Date
    var ends: Date?
    var text: String

    init(id: String = UUID().uuidString, added: Date, ends: Date? = nil, text: String) {
        self.id = id
        self.added = added
        self.ends = ends
        self.text = text
    }

    /// "id|2026-12-10|2026-12-24|text" ("-" for no end).
    var entry: String {
        let endText = ends.map { UpNextLedger.dayString($0) } ?? "-"
        return "\(id)|\(UpNextLedger.dayString(added))|\(endText)|\(text)"
    }

    init?(entry: String) {
        let parts = entry.split(separator: "|", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 4, !parts[0].isEmpty, let added = UpNextLedger.day(from: parts[1]) else { return nil }
        self.init(id: parts[0], added: added, ends: UpNextLedger.day(from: parts[2]), text: parts[3])
    }

    /// Whether the note has run its course by `day`.
    func hasEnded(by day: Date) -> Bool {
        guard let ends else { return false }
        return day > ends
    }
}
