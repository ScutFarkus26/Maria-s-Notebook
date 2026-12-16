//
//  UpNextLedger+DoneFor.swift
//  Cosmic Daybook
//
//  Done for the Morning (plan "Done for the morning"): the day's morning is
//  over, so Up next times nothing on it before noon and Today places its
//  meetings from noon. A day-scoped mark in key-value storage, like Not
//  today; a day gone by is forgotten on the next write. The Sample Class
//  reads its own (`withRecords(in:)`).
//

import Foundation

extension UpNextLedger {

    private static let morningOverKey = keyPrefix + "morningOver"

    /// Whether Danny said he was done for the morning on `day`.
    func morningOver(on day: Date) -> Bool {
        read(Self.morningOverKey).contains(Self.dayString(day))
    }

    /// Marks `day`'s morning over (or not), forgetting days before `today`.
    func setMorningOver(_ isOver: Bool, on day: Date, today: Date) {
        let dayText = Self.dayString(day)
        let todayText = Self.dayString(today)
        var entries = read(Self.morningOverKey).filter { $0 >= todayText && $0 != dayText }
        if isOver { entries.append(dayText) }
        write(Self.morningOverKey, entries.isEmpty ? nil : entries)
    }

    /// The earliest minute anything may be timed from on `day`: `minute`,
    /// or noon once the morning is over.
    func earliestMinute(_ minute: Int, on day: Date) -> Int {
        morningOver(on: day) ? max(minute, ScheduleDayHalf.noon) : minute
    }
}
