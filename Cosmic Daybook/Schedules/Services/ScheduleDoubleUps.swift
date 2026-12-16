// ScheduleDoubleUps.swift
// Who Danny lets have two lessons in one half of a day: the Up next
// exceptions that allow it (`UpNextException.mayDoubleUp`), read for the
// Schedules page, the planner's cards and Claude's schedule tools, so a
// double he chose isn't warned about (`ScheduleDayResolver.twoInHalfWarnings`).
// Notebook only: the Daybook Assistant has no Up next.

import CoreData
import Foundation

enum ScheduleDoubleUps {

    /// The exceptions saved, read once and passed to `allowed(_:on:calendar:)`
    /// for each day.
    @MainActor
    static func exceptions(in context: NSManagedObjectContext) -> [UpNextException] {
        UpNextLedger.synced.forClass(of: context).withRecords(in: context).exceptions
    }

    /// The children (upper-cased IDs) who may have two lessons in each half
    /// of `day`.
    nonisolated static func allowed(
        _ exceptions: [UpNextException], on day: Date, calendar: Calendar = AppCalendar.shared
    ) -> [ScheduleDayHalf: Set<String>] {
        var allowed: [ScheduleDayHalf: Set<String>] = [:]
        for half in ScheduleDayHalf.allCases {
            let children = UpNextException.mayDoubleUp(exceptions, on: day, in: half, calendar: calendar)
            if !children.isEmpty { allowed[half] = children }
        }
        return allowed
    }
}
