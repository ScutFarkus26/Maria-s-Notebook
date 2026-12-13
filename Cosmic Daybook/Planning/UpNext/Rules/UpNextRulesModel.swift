//
//  UpNextRulesModel.swift
//  Cosmic Daybook
//
//  Settings › Up next › How it plans (plan "Up next rules in Settings"):
//  the page edits a draft of the settings; nothing changes until Danny says
//  when it should start (Today, Tomorrow only, Going forward), and Try it
//  plans the next school day with the old settings and the new first.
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
    private(set) var tryIt: UpNextTryIt.Comparison?
    /// The school day Try it, Tomorrow only and Going forward mean.
    private(set) var nextSchoolDay: Date?
    /// "Monday", for the words.
    var nextDayName: String { nextSchoolDay.map { $0.formatted(.dateTime.weekday(.wide)) } ?? "the next school day" }

    @ObservationIgnored var calendar: Calendar = AppCalendar.shared

    var changes: [String] { draft.changes(from: saved) }
    var hasChanges: Bool { draft != saved }

    func load(context: NSManagedObjectContext, now: Date = Date()) {
        saved = UpNextSettingsStore.standing
        draft = saved
        tryIt = nil
        nextSchoolDay = Self.schoolDay(after: now, context: context, calendar: calendar)
    }

    /// Plans the next school day with the saved settings and the draft.
    func runTryIt(context: NSManagedObjectContext, ledger: UpNextLedger) {
        guard let day = nextSchoolDay else { return }
        let loader = UpNextLoader(context: context, ledger: ledger.withRecords(in: context), calendar: calendar)
        let before = loader.load(today: day, settings: saved)
        var afterInput = before.input
        afterInput.settings = draft
        let old = UpNextEngine.plan(before.input).today
        let new = UpNextEngine.plan(afterInput).today
        let input = before.input
        tryIt = UpNextTryIt.compare(before: old, after: new, roster: UpNextTryIt.Roster(
            children: input.children.map(\.id), absent: input.absent[input.today] ?? [],
            names: Dictionary(input.children.map { ($0.id, $0.name) }, uniquingKeysWith: { one, _ in one }),
            lessons: input.lessons.mapValues(\.name)
        ))
    }

    /// Puts the draft into effect from `start`.
    func apply(_ start: StartChoice, context: NSManagedObjectContext, ledger: UpNextLedger, now: Date = Date()) {
        let today = calendar.startOfDay(for: now)
        let next = nextSchoolDay ?? calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let rule: UpNextRulesStart
        switch start {
        case .today:
            rule = .today
            appliedLine = "In use now. The rest of today is planned again."
        case .tomorrowOnly:
            rule = .tomorrowOnly(next)
            appliedLine = "Just for \(nextDayName), then back to before."
        case .goingForward:
            rule = .goingForward(next)
            appliedLine = "From \(nextDayName) on. Today stays as it is."
        }
        undo = UpNextSettingsStore.apply(draft, start: rule, today: today, calendar: calendar)
        if start == .today {
            let marks = ledger.withRecords(in: context)
            marks.requestReplan(on: today)
            if context.hasChanges { _ = context.safeSave() }
        }
        saved = UpNextSettingsStore.standing
        // Tomorrow only leaves the standing settings as they were.
        draft = start == .tomorrowOnly ? saved : draft
        tryIt = nil
    }

    /// Puts back the last change.
    func undoLast() {
        guard let undo else { return }
        UpNextSettingsStore.undo(undo)
        self.undo = nil
        appliedLine = nil
        saved = UpNextSettingsStore.standing
        draft = saved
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
