// MeetingSettings.swift
// The class's meeting settings (plan "Meetings at times", Danny 2026-12-13:
// "I would like to meet with every child once every two weeks. This should
// be adjustable in settings."): how often the guide meets a child whose own
// rhythm is Default, and how long a meeting lasts.
//
// The class default is one synced value under Up next's key prefix, so every
// device reads the same rhythm and no schema change is needed; an unset key
// reads every 2 weeks, as before. A child's own rhythm
// (`CDStudent.meetingRhythmDays`) overrides it.

import Foundation

nonisolated enum MeetingSettings {

    /// Every meeting lasts 10 minutes (Danny, 2026-12-13): one constant, no field.
    static let lengthMinutes = 10

    /// The synced key holding the class default, in school days.
    static let classDaysKey = "UpNext.meetingRhythmDays"

    /// The choices Settings offers for the class default, in school days.
    static let classChoices: [Int] = [1, 5, 10, 15, 20]

    /// The class default, in school days: every 2 weeks until changed.
    static var classDays: Int { classDays(stored: storedClassDays) }

    /// A stored value read safely: anything missing or out of range reads
    /// every 2 weeks.
    static func classDays(stored: Int?) -> Int {
        guard let stored, (1...60).contains(stored) else { return MeetingRhythm.standardClassDays }
        return stored
    }

    /// The raw synced value. iCloud key-value storage first, then the local
    /// copy a device without iCloud keeps.
    private static var storedClassDays: Int? {
        if let value = NSUbiquitousKeyValueStore.default.object(forKey: classDaysKey) as? Int { return value }
        return UserDefaults.standard.object(forKey: classDaysKey) as? Int
    }
}
