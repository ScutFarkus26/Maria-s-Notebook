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
//  "Still need these?" every so many weeks keeps its own key too
//  (`checkInWeeksKey`): an older build that saves `UpNext.rules` again
//  leaves it out. Settings saved before the strand wait limit, Keep a strand
//  moving and Variety became built in are saved again once, so an older
//  build plans with them on as well (`saveAgainForOlderBuilds`).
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
    static let checkInWeeksKey = UpNextLedger.keyPrefix + "checkInWeeks"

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
        // Its own key, else (saved before it had one) the value in the rules.
        if let weeks = store.get(checkInWeeksKey) as? Int { settings.checkInWeeks = weeks }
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
        // Against the key itself, so a value read from the rules is written to its own key too.
        if (store.get(checkInWeeksKey) as? Int) != settings.checkInWeeks {
            store.set(settings.checkInWeeks, checkInWeeksKey)
        }
        // The Merged classes add-on holds the adolescents' time now; older
        // builds still read it here, so every save keeps the add-on's copy.
        if let saved = store.get(MergedClassesFlags.settingsKey) as? String,
           let addOn = MergedClassesSettings.decode(saved) {
            settings.applyLegacyMirror(of: addOn)
        }
        if let text = encode(settings) { store.set(text, rulesKey) }
        NotificationCenter.default.post(name: UpNextLedger.didWrite, object: nil)
    }

    /// Writes the Merged classes add-on's time with the other class where
    /// older builds read it (`adolescentDays`, `Start`, `Length`,
    /// `Subjects`), so an iPad still on an older build keeps the teacher's
    /// times. Keep until two builds after 1.2 build 072 (2026-12-14), then
    /// remove with `applyLegacyMirror`.
    static func mirrorLegacyAdolescent(from addOn: MergedClassesSettings, in store: Backing = .synced) {
        let old = standing(in: store)
        var mirrored = old
        mirrored.applyLegacyMirror(of: addOn)
        if mirrored != old { saveStanding(mirrored, in: store) }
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

    // MARK: Saved again for older builds

    /// Saves again what older builds read as the strand wait limit, Keep a
    /// strand moving or Variety switched off (plan "Up next in three
    /// layers": built in now, and written as on so an older build plans the
    /// same day): the standing settings and both of the schedule's. Only
    /// those two fields change, in the JSON as saved, so a newer build's
    /// fields stay; what already reads on is left alone, so a second run
    /// writes nothing and nothing answers its own write. Nothing saved,
    /// nothing written: a device iCloud hasn't caught up yet would put the
    /// standard settings over the teacher's. Also gives "Still need these?"
    /// its own key the first time, when the rules hold a value of their own.
    /// Returns whether it wrote anything.
    @discardableResult
    static func saveAgainForOlderBuilds(in store: Backing = .synced) -> Bool {
        var wrote = false
        if let text = store.get(rulesKey) as? String, let saved = jsonObject(text),
           let patched = onForOlderBuilds(saved), let again = jsonText(patched) {
            store.set(again, rulesKey)
            wrote = true
        }
        if let text = store.get(scheduleKey) as? String, var saved = jsonObject(text) {
            var patchedAny = false
            for key in ["before", "oneDaySettings"] {
                guard let settings = saved[key] as? [String: Any], let patched = onForOlderBuilds(settings)
                else { continue }
                saved[key] = patched
                patchedAny = true
            }
            if patchedAny, let again = jsonText(saved) {
                store.set(again, scheduleKey)
                wrote = true
            }
        }
        if store.get(checkInWeeksKey) == nil, let text = store.get(rulesKey) as? String,
           let weeks = decode(text)?.checkInWeeks, weeks != UpNextSettings.standard.checkInWeeks {
            store.set(min(max(weeks, 0), 26), checkInWeeksKey)
            wrote = true
        }
        if wrote { NotificationCenter.default.post(name: UpNextLedger.didWrite, object: nil) }
        return wrote
    }

    /// Saved settings (as JSON) with the wait limit on and no built-in rule
    /// off, or nil when an older build already reads them so. A missing
    /// switch counts as off, as older builds read it.
    nonisolated static func onForOlderBuilds(_ saved: [String: Any]) -> [String: Any]? {
        let builtIn = Set(UpNextLeadRule.builtIn.map(\.rawValue))
        let off = saved["leadRulesOff"] as? [String]
        let limitOn = (saved["strandLimitOn"] as? Bool) == true
        guard !limitOn || (off.map({ !builtIn.isDisjoint(with: $0) }) ?? true) else { return nil }
        var patched = saved
        patched["strandLimitOn"] = true
        patched["leadRulesOff"] = (off ?? UpNextLeadRule.standardOff.map(\.rawValue))
            .filter { !builtIn.contains($0) }.sorted()
        return patched
    }

    /// `saveAgainForOlderBuilds` once a launch, and not before the app has
    /// been looking for ten minutes: at launch iCloud may still be bringing
    /// a newer copy of the settings, which a save from this device's older
    /// copy would overwrite.
    static func saveAgainForOlderBuildsOnce(now: Date = Date()) {
        guard !savedAgainThisLaunch else { return }
        let first = firstAskedToSaveAgain ?? now
        firstAskedToSaveAgain = first
        guard now.timeIntervalSince(first) >= 10 * 60 else { return }
        savedAgainThisLaunch = true
        saveAgainForOlderBuilds()
    }

    private static var firstAskedToSaveAgain: Date?
    private static var savedAgainThisLaunch = false

    nonisolated private static func jsonObject(_ text: String) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
    }

    nonisolated private static func jsonText(_ object: [String: Any]) -> String? {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]))
            .flatMap { String(data: $0, encoding: .utf8) }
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
        // Not a rule for planning a day: always the standing one (its own
        // key), which an older build's saved change can't put back to 6.
        settings.checkInWeeks = standing.checkInWeeks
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

extension UpNextSettings {
    /// The add-on's time with the other class, as older builds read it.
    nonisolated mutating func applyLegacyMirror(of addOn: MergedClassesSettings) {
        if let mirror = addOn.legacyMirror {
            adolescentDays = mirror.days
            adolescentStart = mirror.start
            adolescentLength = mirror.length
        } else {
            adolescentDays = []
        }
        adolescentSubjects = addOn.subjects
    }
}
