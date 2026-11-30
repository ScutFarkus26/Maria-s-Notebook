//
//  UpNextSettingsStore.swift
//  Cosmic Daybook
//
//  The Up next settings (Settings › Up next), kept in iCloud key-value
//  storage under the ledger's `UpNext.` prefix so every device plans the same
//  line. An unset key reads its default.
//

import Foundation

enum UpNextSettingsStore {
    static let dailyLimitKey = UpNextLedger.keyPrefix + "dailyLimit"
    static let largestGroupKey = UpNextLedger.keyPrefix + "largestGroup"
    static let waitForGroupKey = UpNextLedger.keyPrefix + "waitForGroupDays"
    static let postponesKey = UpNextLedger.keyPrefix + "postpones"
    static let notReadyFlagKey = UpNextLedger.keyPrefix + "notReadyFlag"

    /// The settings as saved, each within a sensible range.
    static var current: UpNextSettings {
        let store = SyncedPreferencesStore.shared
        func value(_ key: String, _ fallback: Int, _ range: ClosedRange<Int>) -> Int {
            guard let saved = store.get(key: key) as? Int else { return fallback }
            return min(max(saved, range.lowerBound), range.upperBound)
        }
        let standard = UpNextSettings.standard
        var settings = standard
        settings.dailyLimit = value(dailyLimitKey, standard.dailyLimit, 1...12)
        settings.largestGroup = value(largestGroupKey, standard.largestGroup, 1...12)
        settings.waitForGroupDays = value(waitForGroupKey, standard.waitForGroupDays, 0...5)
        settings.postpones = value(postponesKey, standard.postpones, 0...3)
        settings.notReadyFlag = value(notReadyFlagKey, standard.notReadyFlag, 1...5)
        for subject in UpNextSubject.allCases {
            if let raw = store.get(key: modeKey(subject)) as? String, let mode = UpNextMode(rawValue: raw) {
                settings.modes[subject] = mode
            }
        }
        return settings
    }

    /// "UpNext.mode.language": how the subject is planned.
    static func modeKey(_ subject: UpNextSubject) -> String { UpNextLedger.keyPrefix + "mode." + subject.rawValue }

    static func setMode(_ mode: UpNextMode, for subject: UpNextSubject) {
        SyncedPreferencesStore.shared.set(mode.rawValue, forKey: modeKey(subject))
    }
}
