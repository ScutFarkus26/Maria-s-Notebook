// MergedClassesAddOn.swift
// The Merged classes add-on as the notebook reads and writes it (plan
// "Merged classes add-on"): the switch and settings in iCloud key-value
// storage through `SyncedPreferencesStore`, so the Mac and the iPad agree,
// and what an unset switch or unsaved settings read as in this notebook.
//
// `resolved(in:store:today:)` is the one gate: Up next's loader and timing,
// Today, the ready check and Settings all ask it. Attendance never does.

import CoreData
import SwiftUI

/// Whether the add-on is on, and its settings, for one notebook.
nonisolated struct MergedClassesResolved: Sendable, Equatable {
    var isOn: Bool
    var settings: MergedClassesSettings
    /// The guide's weekly blocks in the adolescent room, so a day Schedules
    /// cancels one has no time with them (`MergedClassesWindows`).
    var weeklyTurns: [MergedClassesLegacy.Turn] = []

    /// Off: what a view sees where no notebook set it.
    static let off = MergedClassesResolved(isOn: false, settings: .standard)
}

@MainActor
@Observable
final class MergedClassesAddOn {
    static let shared = MergedClassesAddOn()

    /// Where the switch and settings are read and written: iCloud key-value
    /// storage, or memory for tests (the same backing Up next's settings use,
    /// so a test can hold both in one store).
    typealias Backing = UpNextSettingsStore.Backing

    @ObservationIgnored private let synced = SyncedPreferencesStore.shared
    /// My Class's signals for an unset switch or unsaved settings; nil until read.
    private(set) var signals: Signals?
    @ObservationIgnored private var lastCheck: Date?

    private init() {}

    /// What an unset switch and unsaved settings follow.
    struct Signals: Equatable {
        /// Enrolled children per level (raw values).
        var levels: Set<String>
        /// The guide's weekly blocks in the adolescent room still in effect.
        var turns: [MergedClassesLegacy.Turn]

        /// Nothing read yet: only a stored switch and saved settings count.
        static let empty = Signals(levels: [], turns: [])
    }

    // MARK: - The gate

    /// The add-on in `context`'s notebook: the stored switch, else on when
    /// it has children of the other class and a time set up before the
    /// add-on; the saved settings, else the older setup read into them.
    static func resolved(
        in context: NSManagedObjectContext, store: Backing = .synced, today: Date = Date(),
        calendar: Calendar = AppCalendar.shared
    ) -> MergedClassesResolved {
        // The Sample Class follows My Class (its made-up children and times
        // would turn the add-on on for a teacher who never set it), so Up
        // next, timing, the ready check and Today all agree there.
        if UpNextLedger.isSampleClass(context) {
            return resolve(store: store, signals: shared.signals ?? .empty)
        }
        return resolve(store: store, signals: readSignals(in: context, today: today, calendar: calendar))
    }

    /// The same, from signals already read.
    static func resolve(store: Backing, signals: Signals) -> MergedClassesResolved {
        let rules = MergedClassesLegacy.SavedRules(json: store.get(UpNextSettingsStore.rulesKey) as? String)
        let settings = (store.get(MergedClassesFlags.settingsKey) as? String).flatMap(MergedClassesSettings.decode)
            ?? MergedClassesLegacy.settings(rules: rules, turns: signals.turns)
        let isOn = MergedClassesFlags.resolve(
            stored: store.get(MergedClassesFlags.enabledKey) as? Bool,
            hasOtherClassChildren: signals.levels.contains(settings.level.rawValue),
            hasLegacySetup: MergedClassesLegacy.hasSetup(rules: rules, turns: signals.turns)
        )
        return MergedClassesResolved(isOn: isOn, settings: settings, weeklyTurns: signals.turns)
    }

    /// The notebook's signals: which levels it has, and the guide's weekly
    /// blocks in the adolescent room (stored or named so) that still apply.
    static func readSignals(
        in context: NSManagedObjectContext, today: Date = Date(), calendar: Calendar = AppCalendar.shared
    ) -> Signals {
        let students = DataQueryService(context: context).fetchAllStudents(excludeWithdrawn: true)
        let levels = Set(students.map(\.level.rawValue))
        return Signals(levels: levels, turns: legacyTurns(in: context, today: today, calendar: calendar))
    }

    /// The guide's weekly blocks in the adolescent room that apply on or
    /// after `today`. Only read: the room's stored kind is never rewritten.
    static func legacyTurns(
        in context: NSManagedObjectContext, today: Date = Date(), calendar: Calendar = AppCalendar.shared
    ) -> [MergedClassesLegacy.Turn] {
        guard let room = UpNextClassDay.adolescentRoom(in: context),
              let guide = UpNextClassDay.guideLane(in: context)?.id?.uuidString else { return [] }
        let day = calendar.startOfDay(for: today)
        return TimetableService.blocks(of: room, in: context).compactMap { block in
            guard block.onDay == nil, let weekday = block.weekdayRaw,
                  (block.teacherLaneID ?? "").caseInsensitiveCompare(guide) == .orderedSame,
                  block.validUntil.map({ calendar.startOfDay(for: $0) >= day }) ?? true
            else { return nil }
            return MergedClassesLegacy.Turn(
                weekday: weekday, start: Int(block.startMinute), length: Int(block.lengthMinutes)
            )
        }
    }

    // MARK: - For views

    /// The add-on in My Class, as it stands. Reading it registers the caller
    /// with Observation, so a switch flipped here or on another device
    /// redraws it. Until `refreshSignals` has read My Class, only a stored
    /// switch and saved settings count.
    var current: MergedClassesResolved {
        _ = synced.changeCount
        return Self.resolve(store: .synced, signals: signals ?? .empty)
    }

    var isOn: Bool { current.isOn }
    var settings: MergedClassesSettings { current.settings }

    /// Reads My Class's signals, at most once a minute unless `force`d. Its
    /// own notebook, never the Sample Class, whose made-up children and
    /// times would turn the add-on on for a fresh install.
    func refreshSignals(in myClass: NSManagedObjectContext, force: Bool = false) {
        if !force, let lastCheck, Date().timeIntervalSince(lastCheck) < 60 { return }
        lastCheck = Date()
        let read = Self.readSignals(in: myClass)
        if signals != read { signals = read }
    }

    // MARK: - Writing

    func setEnabled(_ isOn: Bool) {
        Self.setEnabled(isOn, in: .synced)
    }

    static func setEnabled(_ isOn: Bool, in store: Backing) {
        store.set(isOn, MergedClassesFlags.enabledKey)
    }

    /// Saves the settings, and their time where older builds read it.
    func save(_ settings: MergedClassesSettings) {
        Self.save(settings, in: .synced)
    }

    static func save(_ settings: MergedClassesSettings, in store: Backing) {
        guard let text = settings.encoded() else { return }
        store.set(text, MergedClassesFlags.settingsKey)
        UpNextSettingsStore.mirrorLegacyAdolescent(from: settings, in: store)
        NotificationCenter.default.post(name: UpNextLedger.didWrite, object: nil)
    }
}

extension EnvironmentValues {
    /// The Merged classes add-on in My Class. Set for the scene by
    /// `activeClassroomEnvironment`; off where nothing set it.
    @Entry var mergedClasses: MergedClassesResolved = .off
}
