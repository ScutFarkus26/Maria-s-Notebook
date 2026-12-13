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

    /// Every exception saved, ended ones included, oldest first.
    var exceptions: [UpNextException] {
        read(Self.exceptionsKey).compactMap(Self.exception(from:))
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
