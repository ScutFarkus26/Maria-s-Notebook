//
//  StudentUpNextCache.swift
//  Cosmic Daybook
//
//  `StudentUpNext` runs the whole Up next plan for every call: the roster
//  column, the student page and Claude's student_record each ask on their own.
//  This keeps one answer per view context and throws it away when the day
//  turns, when the Up next settings change, or when a save or an edit touches
//  anything the plan reads, so a cached answer is always the one a fresh run
//  would give.
//

import CoreData
import Foundation

@MainActor
final class StudentUpNextCache {

    static let shared = StudentUpNextCache()

    /// The plan's result for the whole roster: who is on the line and where
    /// each child sits in it.
    struct Plan {
        let childIDs: Set<String>
        let isSchoolDay: Bool
        let line: [String: StudentUpNext.LinePick]
    }

    /// What the plan reads: `UpNextLoader`'s fetches (students, lessons, the
    /// record's presentations and assignments, attendance and away times, the
    /// school calendar, strands and their picks) and the marks.
    nonisolated static let inputEntities: Set<String> = UpNextTodayModel.inputEntities.union([
        "Strand", "StrandPick", "LessonSequenceSettings"
    ])

    private struct Entry {
        weak var context: NSManagedObjectContext?
        let changes: ManagedObjectChangeFlag
        var day: Date?
        var settings: UpNextSettings?
        var calendar: Calendar?
        var yearStart: [Int]?
        var generation = 0
        var plan: Plan?
    }

    private var entries: [ObjectIdentifier: Entry] = [:]
    /// Moves when the synced preferences change (the line's key-value marks,
    /// arriving from another device), which no save announces.
    private var preferencesGeneration = 0
    /// How many plans were computed, for tests.
    private(set) var computeCount = 0
    private var observers: [NSObjectProtocol] = []

    init() {
        // Marks arriving from another device, and the ledger's own key-value
        // writes here (Not today, resting, sent back), which no save announces.
        for name in [Notification.Name.syncedPreferencesDidChange, UpNextLedger.didWrite] {
            observers.append(NotificationCenter.default.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.preferencesGeneration += 1 }
            })
        }
    }

    /// The cached plan for `context` on `today`, computing it when there is
    /// none or an input moved.
    func plan(
        in context: NSManagedObjectContext, today: Date, settings: UpNextSettings, calendar: Calendar,
        compute: () -> Plan
    ) -> Plan {
        let key = ObjectIdentifier(context)
        // A freed context's address can be reused: drop entries whose context is gone.
        entries = entries.filter { $0.value.context != nil }
        if entries[key]?.context !== context {
            entries[key] = Entry(
                context: context,
                changes: ManagedObjectChangeFlag(entityNames: Self.inputEntities, context: context)
            )
        }
        guard var entry = entries[key] else { return compute() }
        let day = calendar.startOfDay(for: today)
        let defaults = UserDefaults.standard
        let yearStart = [
            defaults.integer(forKey: UserDefaultsKeys.schoolYearStartMonth),
            defaults.integer(forKey: UserDefaultsKeys.schoolYearStartDay)
        ]
        // Consuming clears the flag, so a change that lands while the plan is
        // computed sets it again for the next call.
        let changed = entry.changes.consume(pendingIn: context)
        if !changed, let plan = entry.plan, entry.day == day, entry.settings == settings,
           entry.calendar == calendar, entry.yearStart == yearStart, entry.generation == preferencesGeneration {
            return plan
        }
        let plan = compute()
        computeCount += 1
        entry.plan = plan
        entry.day = day
        entry.settings = settings
        entry.calendar = calendar
        entry.yearStart = yearStart
        entry.generation = preferencesGeneration
        entries[key] = entry
        return plan
    }

    /// Forgets every cached plan.
    func reset() {
        entries.removeAll()
    }
}
