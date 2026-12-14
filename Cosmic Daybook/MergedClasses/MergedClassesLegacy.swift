// MergedClassesLegacy.swift
// Reads a notebook set up before the Merged classes add-on into its
// settings, while the add-on's own settings were never saved (plan "Merged
// classes add-on", migration). Pure: `MergedClassesAddOn` gathers the inputs.
//
// The times come, in this order, from the guide's weekly blocks in the
// adolescent room (what plans today, so Up next plans the same days before
// and after), else from Up next's saved adolescent days, start and length,
// else none. The room's stored kind ("adolescentRoom") is only read, never
// rewritten.

import Foundation

nonisolated enum MergedClassesLegacy {

    /// One of the guide's weekly blocks in the adolescent room.
    nonisolated struct Turn: Sendable, Hashable {
        /// A `Weekday` raw value.
        var weekday: String
        var start: Int
        var length: Int
    }

    /// What Up next's saved `UpNext.rules` JSON says about the adolescents,
    /// read from the raw JSON so a missing key stays missing (the decoder
    /// would fill in the standard).
    nonisolated struct SavedRules: Sendable, Equatable {
        var days: [String]?
        var start: Int?
        var length: Int?
        var subjects: [String]?

        static let none = SavedRules()

        init(days: [String]? = nil, start: Int? = nil, length: Int? = nil, subjects: [String]? = nil) {
            self.days = days
            self.start = start
            self.length = length
            self.subjects = subjects
        }

        init(json text: String?) {
            guard let text,
                  let object = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
            else { self = .none; return }
            self.init(
                days: object["adolescentDays"] as? [String],
                start: object["adolescentStart"] as? Int,
                length: object["adolescentLength"] as? Int,
                subjects: object["adolescentSubjects"] as? [String]
            )
        }

        /// Days saved and not empty.
        var hasDays: Bool { !(days ?? []).isEmpty }

        /// Days saved that someone chose: not empty and not the old
        /// standard (Tuesday and Thursday), which every How it plans save on
        /// an older build wrote whether or not the teacher had the other class.
        var hasChosenDays: Bool {
            guard let days, !days.isEmpty else { return false }
            return Set(days) != Set(MergedClassesLegacy.oldStandardDays)
        }
    }

    /// The adolescent days Up next's standard had before the add-on.
    static let oldStandardDays = ["Tuesday", "Thursday"]

    /// Whether the notebook was set up before the add-on: the guide teaches
    /// a weekly block in the adolescent room, or Up next has saved adolescent
    /// days other than the old standard (which older builds saved for every
    /// notebook). A bare room isn't enough: every notebook gets a starter
    /// "Adolescent room" lane.
    static func hasSetup(rules: SavedRules, turns: [Turn]) -> Bool {
        rules.hasChosenDays || !turns.isEmpty
    }

    /// The settings a notebook set up before the add-on reads as.
    static func settings(rules: SavedRules, turns: [Turn]) -> MergedClassesSettings {
        var settings = MergedClassesSettings.standard
        if !turns.isEmpty {
            var seen = Set<Turn>()
            let unique = turns.filter { seen.insert($0).inserted }
                .sorted {
                    (MergedClassesSettings.order($0.weekday), $0.start)
                        < (MergedClassesSettings.order($1.weekday), $1.start)
                }
            settings.times = unique.map {
                MergedClassesSettings.Time(id: id(for: $0), weekday: $0.weekday, start: $0.start, length: $0.length)
            }
        } else if let days = rules.days, !days.isEmpty {
            let start = rules.start ?? 10 * 60 + 15
            let length = rules.length ?? 45
            let valid = MergedClassesSettings.schoolWeekdays.filter(days.contains)
            settings.times = valid.map {
                let turn = Turn(weekday: $0, start: start, length: length)
                return MergedClassesSettings.Time(id: id(for: turn), weekday: $0, start: start, length: length)
            }
        }
        if let raw = rules.subjects {
            let subjects = Set(raw.compactMap(UpNextSubject.init(rawValue:)))
            if !subjects.isEmpty { settings.subjects = subjects }
        }
        return settings
    }

    /// The same id for the same time on every read, so a list in Settings
    /// keeps its rows while the settings are still unsaved.
    static func id(for turn: Turn) -> UUID {
        let text = "\(turn.weekday)|\(turn.start)|\(turn.length)"
        var bytes = [UInt8](repeating: 0, count: 16)
        // FNV-1a over the text, spread across the 16 bytes.
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        var second = hash ^ 0x9e37_79b9_7f4a_7c15
        for index in 0..<8 {
            bytes[index] = UInt8(truncatingIfNeeded: hash >> (8 * UInt64(index)))
            second = second &* 0x0000_0100_0000_01b3
            bytes[8 + index] = UInt8(truncatingIfNeeded: second >> (8 * UInt64(index)))
        }
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }
}
