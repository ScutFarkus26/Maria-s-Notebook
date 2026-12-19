//
//  SchedulesSettingsTime.swift
//  Cosmic Daybook
//
//  The small conversions and lines Settings › Schedules makes: minutes to
//  a time picker's date and back, the standard blocks' line, and the days
//  ahead with times of their own.
//

import Foundation

/// The small conversions Settings › Schedules makes.
enum SchedulesSettingsTime {
    /// Today at `minute` after midnight, for a time picker.
    static func date(minute: Int, calendar: Calendar = AppCalendar.shared) -> Date {
        calendar.date(byAdding: .minute, value: minute, to: calendar.startOfDay(for: Date())) ?? Date()
    }

    static func minute(of date: Date, calendar: Calendar = AppCalendar.shared) -> Int {
        TimetableDay.minute(of: date, calendar: calendar)
    }

    /// "lunch, recess and quiet time".
    static func list(_ titles: [String]) -> String {
        let lower = titles.map { $0.lowercased() }
        guard lower.count > 1 else { return lower.first ?? "" }
        return lower.dropLast().joined(separator: ", ") + " and " + (lower.last ?? "")
    }

    /// The line under the Add button, naming only the blocks it adds:
    /// "Quiet time 1:00–1:30, Monday to Friday. Change it later on the
    /// Schedules page." It used to name all three whatever was missing.
    static func standardBlocksLine(_ missing: [String]) -> String {
        let blocks = UpNextClassDay.standardBlocks.filter { missing.contains($0.title) }
        let parts = blocks.enumerated().map { index, block in
            let title = index == 0 ? block.title : block.title.lowercased()
            let range = "\(TimetableDay.clockText(block.start))–\(TimetableDay.clockText(block.start + block.length))"
            return "\(title) \(range)"
        }
        guard let last = parts.last else { return "" }
        let named = parts.count > 1 ? parts.dropLast().joined(separator: ", ") + " and " + last : last
        let them = parts.count > 1 ? "them" : "it"
        return named + ", Monday to Friday. Change \(them) later on the Schedules page."
    }

    /// The days from `day` on with times of their own, in order.
    @MainActor
    static func upcomingChanges(ledger: UpNextLedger, from day: Date) -> [SchedulesSettingsView.DayChange] {
        let today = UpNextLedger.dayString(day)
        return ledger.stamped(UpNextLedger.dayTimesKey)
            .filter { $0.key != UpNextLedger.everyScope && $0.key >= today }
            .compactMap { scope, value in
                guard let date = UpNextLedger.day(from: scope),
                      let times = UpNextLedger.DayTimes(value: value.value) else { return nil }
                return SchedulesSettingsView.DayChange(day: date, times: times)
            }
            .sorted { $0.day < $1.day }
    }
}
