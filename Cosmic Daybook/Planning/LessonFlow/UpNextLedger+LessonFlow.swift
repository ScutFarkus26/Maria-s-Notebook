// UpNextLedger+LessonFlow.swift
// What How did it go? remembers about each child that the record itself
// doesn't hold (plan "Giving a lesson", steps 3 and 4), kept as Up next's
// marks (`CDUpNextMark`, schema 27; no schema change), records only:
//
// - Shaky: `UpNext.shaky.<child>` = "lesson|day". Got it is the default for a
//   child who took part, so only Shaky is kept; a later Got it on the same
//   lesson clears it. The ready check and meetings read it.
// - Why not ready: `UpNext.notReadyWhy.<child>` = "lesson|day|reason", the
//   newest for a lesson standing. Meetings read it; More support's two-day
//   wait and More practice's work are written where they belong.
//
// Always reached through `withRecords(in:)`, which keeps these keys out of
// iCloud key-value storage (`keepsRecordsOnly`).

import Foundation

/// Got it or Shaky, for a child who took part.
nonisolated enum LessonUnderstanding: String, CaseIterable, Identifiable, Sendable {
    case gotIt, shaky

    var id: String { rawValue }

    var title: String {
        switch self {
        case .gotIt: "Got it"
        case .shaky: "Shaky"
        }
    }
}

/// Why a child wasn't ready, and what happens next.
nonisolated enum NotReadyReason: String, CaseIterable, Identifiable, Sendable {
    /// Practice work is made, Needed first; the lesson is tried again once it's done.
    case morePractice = "practice"
    /// A note; the lesson is tried again in two school days.
    case moreSupport = "support"
    /// The same lesson goes back into Up next.
    case presentAgain = "again"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .morePractice: "More practice"
        case .moreSupport: "More support"
        case .presentAgain: "Present again"
        }
    }

    /// "Not ready: more practice first", as meetings and the ready check say it.
    var line: String {
        switch self {
        case .morePractice: "Not ready: more practice first"
        case .moreSupport: "Not ready: more support, tried again in 2 days"
        case .presentAgain: "Not ready: to present again"
        }
    }

    /// School days before the lesson is tried again (More support).
    static let supportWaitDays = 2
}

extension UpNextLedger {
    nonisolated static let shakyKeyPrefix = keyPrefix + "shaky."
    nonisolated static let notReadyWhyKeyPrefix = keyPrefix + "notReadyWhy."
    nonisolated static func shakyKey(_ childID: String) -> String { shakyKeyPrefix + childID.uppercased() }
    nonisolated static func notReadyWhyKey(_ childID: String) -> String {
        notReadyWhyKeyPrefix + childID.uppercased()
    }

    // MARK: - Shaky

    /// lesson (upper-cased) → the newest day she was Shaky on it.
    func shaky(for childID: String) -> [String: Date] {
        var result: [String: Date] = [:]
        for entry in read(Self.shakyKey(childID)) {
            let parts = entry.split(separator: "|").map(String.init)
            guard parts.count == 2, let day = Self.day(from: parts[1]) else { continue }
            let lesson = parts[0].uppercased()
            result[lesson] = max(result[lesson] ?? day, day)
        }
        return result
    }

    /// Marks her Shaky on a lesson (one mark per lesson, the newest day), or
    /// with `.gotIt` clears it.
    func setUnderstanding(_ understanding: LessonUnderstanding, childID: String, lessonID: String, on day: Date) {
        let key = Self.shakyKey(childID)
        let entries = read(key)
        let prefix = lessonID.uppercased() + "|"
        var kept = entries.filter { !$0.uppercased().hasPrefix(prefix) }
        if understanding == .shaky { kept.append(prefix + Self.dayString(day)) }
        if kept != entries { write(key, kept.isEmpty ? nil : kept) }
    }

    // MARK: - Why not ready

    /// lesson (upper-cased) → why she wasn't ready, and the day.
    func notReadyWhy(for childID: String) -> [String: (reason: NotReadyReason, day: Date)] {
        var result: [String: (reason: NotReadyReason, day: Date)] = [:]
        for entry in read(Self.notReadyWhyKey(childID)) {
            let parts = entry.split(separator: "|").map(String.init)
            guard parts.count == 3, let day = Self.day(from: parts[1]),
                  let reason = NotReadyReason(rawValue: parts[2]) else { continue }
            let lesson = parts[0].uppercased()
            if let old = result[lesson], old.day > day { continue }
            result[lesson] = (reason, day)
        }
        return result
    }

    /// Why she wasn't ready for a lesson on `day` (nil clears it).
    func setNotReadyWhy(_ reason: NotReadyReason?, childID: String, lessonID: String, on day: Date) {
        let key = Self.notReadyWhyKey(childID)
        let entries = read(key)
        let prefix = lessonID.uppercased() + "|"
        var kept = entries.filter { !$0.uppercased().hasPrefix(prefix) }
        if let reason { kept.append(prefix + Self.dayString(day) + "|" + reason.rawValue) }
        if kept != entries { write(key, kept.isEmpty ? nil : kept) }
    }
}
