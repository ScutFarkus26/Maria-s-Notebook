//
//  UpNextLedger+Exceptions.swift
//  Cosmic Daybook
//
//  Where Up next's exceptions are kept (plan "Up next rules in Settings",
//  step 3): one Up next mark per exception under `UpNext.exceptions`, its
//  value the exception as JSON, so they sync and back up as records
//  (`CDUpNextMark`) with no schema change. A change is the old entry taken
//  out and the new one put in. The keep together / keep apart pairs set
//  before (`UpNextLedger+Pairs`, `keep_together`) are still read alongside.
//

import Foundation

extension UpNextLedger {

    nonisolated static let exceptionsKey = keyPrefix + "exceptions"

    /// Every exception saved, ended ones included, oldest first. Two copies
    /// of one (two devices that each rewrote it) read as one (`winningCopies`).
    var exceptions: [UpNextException] {
        Self.winningCopies(read(Self.exceptionsKey)).compactMap(Self.exception(from:))
    }

    /// `entries` with each exception kept once: of the copies that share an
    /// id, an ended one, then the one kept or added earliest, then the one
    /// ended earliest, then the first in text order. The same entries give
    /// the same answer on every device. An entry this build can't read stays.
    nonisolated static func winningCopies(_ entries: [String]) -> [String] {
        let decoded = entries.map { entry in Self.exception(from: entry).map { (entry, $0) } }
        var winners: [String: (String, UpNextException)] = [:]
        for case let (entry, exception)? in decoded {
            let id = exception.id.uppercased()
            if let current = winners[id], !isPreferred((entry, exception), over: current) { continue }
            winners[id] = (entry, exception)
        }
        guard winners.count < decoded.compactMap({ $0 }).count else { return entries }
        // Each winner once, where it stands in `entries`.
        var placed: Set<String> = []
        return zip(entries, decoded).compactMap { entry, pair in
            guard let exception = pair?.1 else { return entry }
            let id = exception.id.uppercased()
            guard winners[id]?.0 == entry, placed.insert(id).inserted else { return nil }
            return entry
        }
    }

    /// Whether one copy of an exception wins over another of the same id.
    nonisolated private static func isPreferred(
        _ one: (String, UpNextException), over other: (String, UpNextException)
    ) -> Bool {
        let (left, right) = (one.1, other.1)
        if (left.endedOn != nil) != (right.endedOn != nil) { return left.endedOn != nil }
        let keptOrAdded = { (exception: UpNextException) -> String in
            exception.keptOn ?? exception.addedAt.map { dayString($0) } ?? "~"
        }
        if keptOrAdded(left) != keptOrAdded(right) { return keptOrAdded(left) < keptOrAdded(right) }
        let added = (left.addedAt ?? .distantFuture, right.addedAt ?? .distantFuture)
        if added.0 != added.1 { return added.0 < added.1 }
        let ended = (left.endedOn ?? "~", right.endedOn ?? "~")
        if ended.0 != ended.1 { return ended.0 < ended.1 }
        return one.0 < other.0
    }

    /// Saves `exception`, replacing the one with its id.
    func saveException(_ exception: UpNextException) {
        let entries = read(Self.exceptionsKey)
        var kept = entries.filter { Self.exception(from: $0)?.id != exception.id }
        if let entry = Self.entry(exception) { kept.append(entry) }
        if kept != entries { write(Self.exceptionsKey, kept.isEmpty ? nil : kept) }
    }

    /// Takes an exception out for good.
    func removeException(id: String) {
        let entries = read(Self.exceptionsKey)
        let kept = entries.filter { Self.exception(from: $0)?.id != id }
        if kept != entries { write(Self.exceptionsKey, kept.isEmpty ? nil : kept) }
    }

    /// Lets go of exceptions ended more than 30 days before `today`. An
    /// entry this build can't read (a newer build's) is kept, never deleted.
    func letGoOfOldExceptions(today: Date, calendar: Calendar = AppCalendar.shared) {
        let entries = read(Self.exceptionsKey)
        let kept = entries.filter { entry in
            Self.exception(from: entry).map { !$0.isLetGo(on: today, calendar: calendar) } ?? true
        }
        if kept != entries { write(Self.exceptionsKey, kept.isEmpty ? nil : kept) }
    }

    nonisolated static func entry(_ exception: UpNextException) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(exception)).flatMap { String(data: $0, encoding: .utf8) }
    }

    nonisolated static func exception(from entry: String) -> UpNextException? {
        try? JSONDecoder().decode(UpNextException.self, from: Data(entry.utf8))
    }
}
