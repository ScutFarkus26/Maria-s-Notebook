//
//  UpNextSettingsStore.swift
//  Cosmic Daybook
//
//  The Up next settings (Settings › Up next), kept in iCloud key-value
//  storage under the ledger's `UpNext.` prefix so every device plans the same
//  line. An unset key reads its default.
//
//  The four first numbers and each subject's mode keep their own keys, which
//  older builds read; every setting of How it plans (plan "Up next rules in
//  Settings") is one JSON value at `UpNext.rules`. When a change starts
//  (Today, Tomorrow only, Going forward) is kept at `UpNext.rulesSchedule`,
//  and `settings(for:)` is the one place that resolves a day's settings.
//
//  Each subject's mode is set only by Subjects (`setMode`): How it plans
//  never writes a mode, and a day's settings always carry the standing
//  modes, so an applied or undone change can't put an old mode back.
//  Only My Class changes these: the Sample Class shows them read-only
//  (`UpNextRulesModel`).
//

import Foundation

enum UpNextSettingsStore {
    // "UpNext.dailyLimit" is no longer read (time is the only limit since
    // 2026-12-11); its synced value stays for older builds.
    static let largestGroupKey = UpNextLedger.keyPrefix + "largestGroup"
    static let waitForGroupKey = UpNextLedger.keyPrefix + "waitForGroupDays"
    static let postponesKey = UpNextLedger.keyPrefix + "postpones"
    static let notReadyFlagKey = UpNextLedger.keyPrefix + "notReadyFlag"
    static let rulesKey = UpNextLedger.keyPrefix + "rules"
    static let scheduleKey = UpNextLedger.keyPrefix + "rulesSchedule"

    /// Where the settings are read and written: iCloud key-value storage,
    /// or memory for tests.
    struct Backing {
        var get: (String) -> Any?
        var set: (Any?, String) -> Void

        static var synced: Backing {
            Backing(
                get: { SyncedPreferencesStore.shared.get(key: $0) },
                set: { SyncedPreferencesStore.shared.set($0, forKey: $1) }
            )
        }

        /// A store of its own in memory, for tests.
        static func memory() -> Backing {
            final class Box { var values: [String: Any] = [:] }
            let box = Box()
            return Backing(get: { box.values[$0] }, set: { box.values[$1] = $0 })
        }
    }

    /// Today's settings.
    static var current: UpNextSettings { settings(for: Date()) }

    /// The settings Up next plans `day` with: a Tomorrow only change on its
    /// day, the settings from before a Going forward change on the days
    /// before it starts, else the standing ones.
    static func settings(
        for day: Date, calendar: Calendar = AppCalendar.shared, in store: Backing = .synced
    ) -> UpNextSettings {
        schedule(in: store).resolve(standing: standing(in: store), on: day, calendar: calendar)
    }

    /// The standing settings, as saved, each within its range.
    static var standing: UpNextSettings { standing(in: .synced) }

    static func standing(in store: Backing) -> UpNextSettings {
        func value(_ key: String, _ fallback: Int, _ range: ClosedRange<Int>) -> Int {
            guard let saved = store.get(key) as? Int else { return fallback }
            return min(max(saved, range.lowerBound), range.upperBound)
        }
        var settings = (store.get(rulesKey) as? String).flatMap(decode) ?? .standard
        let standard = UpNextSettings.standard
        settings.largestGroup = value(largestGroupKey, standard.largestGroup, 1...12)
        settings.waitForGroupDays = value(waitForGroupKey, standard.waitForGroupDays, 0...5)
        settings.postpones = value(postponesKey, standard.postpones, 0...3)
        settings.notReadyFlag = value(notReadyFlagKey, standard.notReadyFlag, 1...5)
        settings.modes = [:]
        for subject in UpNextSubject.allCases {
            if let raw = store.get(modeKey(subject)) as? String, let mode = UpNextMode(rawValue: raw) {
                settings.modes[subject] = mode
            }
        }
        return settings.clamped()
    }

    /// Saves the standing settings: the old keys where older builds read them, the rest as one value.
    /// The modes are left as they are: only Subjects sets them (`setMode`).
    static func saveStanding(_ settings: UpNextSettings, in store: Backing = .synced) {
        let old = standing(in: store)
        var settings = settings
        settings.modes = old.modes
        if old.largestGroup != settings.largestGroup { store.set(settings.largestGroup, largestGroupKey) }
        if old.waitForGroupDays != settings.waitForGroupDays {
            store.set(settings.waitForGroupDays, waitForGroupKey)
        }
        if old.postpones != settings.postpones { store.set(settings.postpones, postponesKey) }
        if old.notReadyFlag != settings.notReadyFlag { store.set(settings.notReadyFlag, notReadyFlagKey) }
        if let text = encode(settings) { store.set(text, rulesKey) }
        NotificationCenter.default.post(name: UpNextLedger.didWrite, object: nil)
    }

    /// "UpNext.mode.language": how the subject is planned.
    static func modeKey(_ subject: UpNextSubject) -> String { UpNextLedger.keyPrefix + "mode." + subject.rawValue }

    static func setMode(_ mode: UpNextMode, for subject: UpNextSubject) {
        SyncedPreferencesStore.shared.set(mode.rawValue, forKey: modeKey(subject))
    }

    // MARK: When a change starts

    static func schedule(in store: Backing = .synced) -> UpNextRulesSchedule {
        (store.get(scheduleKey) as? String)
            .flatMap { try? JSONDecoder().decode(UpNextRulesSchedule.self, from: Data($0.utf8)) } ?? .none
    }

    static func setSchedule(_ newValue: UpNextRulesSchedule, in store: Backing = .synced) {
        let text = (try? JSONEncoder().encode(newValue)).flatMap { String(data: $0, encoding: .utf8) }
        store.set(newValue == .none ? nil : text, scheduleKey)
        NotificationCenter.default.post(name: UpNextLedger.didWrite, object: nil)
    }

    /// Puts a change into effect (`UpNextRulesSchedule.applying`). Returns
    /// what to put back for Undo.
    @discardableResult
    static func apply(
        _ settings: UpNextSettings, start: UpNextRulesStart, today: Date, calendar: Calendar = AppCalendar.shared,
        in store: Backing = .synced
    ) -> (standing: UpNextSettings, schedule: UpNextRulesSchedule) {
        let before = (standing(in: store), schedule(in: store))
        // How it plans never changes a mode: the draft's are as they were when the page opened.
        var settings = settings
        settings.modes = before.0.modes
        let (newStanding, newSchedule) = before.1.applying(
            settings, start: start, standing: before.0, today: today, calendar: calendar
        )
        if newStanding != before.0 { saveStanding(newStanding, in: store) }
        if newSchedule != before.1 { setSchedule(newSchedule, in: store) }
        return before
    }

    /// Puts back what `apply` returned, leaving the modes as they are now.
    static func undo(_ saved: (standing: UpNextSettings, schedule: UpNextRulesSchedule), in store: Backing = .synced) {
        let now = standing(in: store)
        var putBack = saved.standing
        putBack.modes = now.modes
        if now != putBack { saveStanding(putBack, in: store) }
        if schedule(in: store) != saved.schedule { setSchedule(saved.schedule, in: store) }
    }

    static func encode(_ settings: UpNextSettings) -> String? {
        (try? JSONEncoder().encode(settings)).flatMap { String(data: $0, encoding: .utf8) }
    }

    static func decode(_ text: String) -> UpNextSettings? {
        try? JSONDecoder().decode(UpNextSettings.self, from: Data(text.utf8))
    }
}

/// When a change to How it plans starts (Settings' "When should this start?").
nonisolated enum UpNextRulesStart: Sendable, Equatable {
    /// Now: the rest of today is planned again, then it stays.
    case today
    /// Only on this school day, then back to before.
    case tomorrowOnly(Date)
    /// From this school day on; today stays as it is.
    case goingForward(Date)
}

/// The days a change hasn't reached yet, or a one-day change: pure, so tests
/// and every device resolve a day the same way.
nonisolated struct UpNextRulesSchedule: Sendable, Equatable, Codable {
    /// Days before `until` (yyyy-MM-dd) plan with `before`.
    var until: String?
    var before: UpNextSettings?
    /// The one day (yyyy-MM-dd) that plans with `oneDaySettings`.
    var oneDay: String?
    var oneDaySettings: UpNextSettings?

    static let none = UpNextRulesSchedule()

    /// The settings `day` plans with. Always with the standing modes: a
    /// change kept for later carries the modes of when it was made, and
    /// only Subjects sets a mode.
    func resolve(standing: UpNextSettings, on day: Date, calendar: Calendar) -> UpNextSettings {
        let stamp = UpNextLedger.dayString(day, calendar: calendar)
        var settings = standing
        if let oneDay, oneDay == stamp, let oneDaySettings {
            settings = oneDaySettings
        } else if let until, stamp < until, let before {
            settings = before
        }
        settings.modes = standing.modes
        return settings
    }

    /// The standing settings and schedule after a change starting at `start`.
    /// Anything over (a one-day change before today, a Going forward that
    /// has started) is let go.
    func applying(
        _ settings: UpNextSettings, start: UpNextRulesStart, standing: UpNextSettings, today: Date,
        calendar: Calendar
    ) -> (UpNextSettings, UpNextRulesSchedule) {
        let todayStamp = UpNextLedger.dayString(today, calendar: calendar)
        var next = self
        if let day = next.oneDay, day < todayStamp { next.oneDay = nil; next.oneDaySettings = nil }
        if let day = next.until, day <= todayStamp { next.until = nil; next.before = nil }
        switch start {
        case .today:
            next.until = nil
            next.before = nil
            return (settings, next)
        case .tomorrowOnly(let day):
            next.oneDay = UpNextLedger.dayString(day, calendar: calendar)
            next.oneDaySettings = settings
            return (standing, next)
        case .goingForward(let day):
            // Today keeps what it plans with now.
            next.before = resolve(standing: standing, on: today, calendar: calendar)
            next.until = UpNextLedger.dayString(day, calendar: calendar)
            return (settings, next)
        }
    }
}
