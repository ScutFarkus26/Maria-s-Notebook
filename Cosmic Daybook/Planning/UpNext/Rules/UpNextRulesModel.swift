//
//  UpNextRulesModel.swift
//  Cosmic Daybook
//
//  Settings › Up next › How it plans (plan "Up next rules in Settings"):
//  the page edits a draft of the settings; nothing changes until Danny says
//  when it should start (Today, Tomorrow only, Going forward), and Try it
//  plans the next school day with the old settings and the new first.
//
//  The settings are My Class's (iCloud key-value storage). In the Sample
//  Class the page can be tried but not put into use: Apply and Undo do
//  nothing there, so practice never changes how My Class is planned.
//

import CoreData
import Foundation
import Observation

@Observable
@MainActor
final class UpNextRulesModel {
    /// The standing settings as saved.
    private(set) var saved = UpNextSettings.standard
    /// What the page shows and edits.
    var draft = UpNextSettings.standard
    /// The last change put into effect, for Undo.
    private(set) var undo: (standing: UpNextSettings, schedule: UpNextRulesSchedule)?
    /// "Going forward from Monday", after a change.
    private(set) var appliedLine: String?
    /// How many changes were put into effect while the page was open: an
    /// assistant's proposal looked at goes once its change is (`UpNextAssistantSection`).
    private(set) var appliedCount = 0
    /// Whether undoing the last change plans the rest of today again.
    @ObservationIgnored private var undoReplans = false
    private(set) var tryIt: UpNextTryIt.Comparison?
    /// The school day Try it, Tomorrow only and Going forward mean.
    private(set) var nextSchoolDay: Date?
    /// "Monday", for the words.
    var nextDayName: String { nextSchoolDay.map { $0.formatted(.dateTime.weekday(.wide)) } ?? "the next school day" }

    @ObservationIgnored var calendar: Calendar = AppCalendar.shared
    /// Where the settings are kept; memory in tests.
    @ObservationIgnored var store: UpNextSettingsStore.Backing = .synced

    var changes: [String] { draft.changes(from: saved) }
    var hasChanges: Bool { draft != saved }

    func load(context: NSManagedObjectContext, now: Date = Date()) {
        saved = UpNextSettingsStore.standing(in: store)
        draft = saved
        tryIt = nil
        nextSchoolDay = Self.schoolDay(after: now, context: context, calendar: calendar)
    }

    /// Plans the next school day with the saved settings and the draft.
    func runTryIt(context: NSManagedObjectContext, ledger: UpNextLedger) {
        guard let day = nextSchoolDay else { return }
        let loader = UpNextLoader(context: context, ledger: ledger.withRecords(in: context), calendar: calendar)
        // Loaded twice: the practice settings shape what the loader reads.
        // "Now" is what that day plans with (a Tomorrow only or Going
        // forward change included); the changes keep the day's modes.
        let now = UpNextSettingsStore.settings(for: day, calendar: calendar, in: store)
        var changed = draft
        changed.modes = now.modes
        let before = loader.load(today: day, settings: now)
        let after = loader.load(today: day, settings: changed)
        let old = UpNextEngine.plan(before.input).today
        let new = UpNextEngine.plan(after.input).today
        let input = before.input
        tryIt = UpNextTryIt.compare(before: old, after: new, roster: UpNextTryIt.Roster(
            children: input.children.map(\.id), absent: input.absent[input.today] ?? [],
            names: Dictionary(input.children.map { ($0.id, $0.name) }, uniquingKeysWith: { one, _ in one }),
            lessons: input.lessons.mapValues(\.name)
        ))
    }

    /// Puts the draft into effect from `start`.
    func apply(_ start: StartChoice, context: NSManagedObjectContext, ledger: UpNextLedger, now: Date = Date()) {
        // The Sample Class never changes My Class's settings.
        guard !ledger.isSampleClass, !UpNextLedger.isSampleClass(context) else { return }
        let today = calendar.startOfDay(for: now)
        let next = nextSchoolDay ?? calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let rule: UpNextRulesStart
        switch start {
        case .today:
            rule = .today
            appliedLine = "In use now. The rest of today will be planned again."
        case .tomorrowOnly:
            rule = .tomorrowOnly(next)
            appliedLine = "Just for \(nextDayName), then back to before."
        case .goingForward:
            rule = .goingForward(next)
            appliedLine = "From \(nextDayName) on. Today stays as it is."
        }
        undo = UpNextSettingsStore.apply(draft, start: rule, today: today, calendar: calendar, in: store)
        appliedCount += 1
        undoReplans = start == .today
        if start == .today { Self.requestReplan(on: today, context: context, ledger: ledger) }
        saved = UpNextSettingsStore.standing(in: store)
        // Tomorrow only leaves the standing settings as they were; the modes
        // are always the saved ones (only Subjects sets them).
        draft = start == .tomorrowOnly ? saved : draft
        draft.modes = saved.modes
        tryIt = nil
    }

    /// Puts back the last change; after a Today start, today is planned
    /// again with the settings put back.
    func undoLast(context: NSManagedObjectContext, ledger: UpNextLedger, now: Date = Date()) {
        guard let undo, !ledger.isSampleClass, !UpNextLedger.isSampleClass(context) else { return }
        UpNextSettingsStore.undo(undo, in: store)
        if undoReplans {
            Self.requestReplan(on: calendar.startOfDay(for: now), context: context, ledger: ledger)
            undoReplans = false
        }
        self.undo = nil
        appliedLine = nil
        saved = UpNextSettingsStore.standing(in: store)
        draft = saved
    }

    private static func requestReplan(on day: Date, context: NSManagedObjectContext, ledger: UpNextLedger) {
        ledger.withRecords(in: context).requestReplan(on: day)
        if context.hasChanges { _ = context.safeSave() }
    }

    func discardDraft() {
        draft = saved
        tryIt = nil
    }

    enum StartChoice: Equatable { case today, tomorrowOnly, goingForward }

    private static func schoolDay(after day: Date, context: NSManagedObjectContext, calendar: Calendar) -> Date? {
        var cursor = calendar.startOfDay(for: day)
        for _ in 0..<21 {
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { return nil }
            cursor = next
            if SchoolDayChecker.isSchoolDay(cursor, using: context) { return cursor }
        }
        return nil
    }
}
