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
//  Done for the Day leaves a mark the same way (plan "Up next as day
//  columns"): the day it was done on and the lessons it moved, so Up next's
//  Calendar ticks the day and shows them crossed out there, and plans
//  nothing more on it.
//

import Foundation

extension UpNextLedger {

    private static let morningOverKey = keyPrefix + "morningOver"
    private static let dayDoneKey = keyPrefix + "dayDone"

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

    // MARK: - Done for the Day

    /// The days Done for the Day was done on, from the last write's today
    /// on: each with the lessons it moved off (none when it moved only
    /// meetings).
    var daysDone: [Date: [UpNextToken]] {
        var result: [Date: [UpNextToken]] = [:]
        for entry in read(Self.dayDoneKey) {
            let parts = entry.split(separator: "|", maxSplits: 1).map(String.init)
            guard let first = parts.first, let day = Self.day(from: first) else { continue }
            if result[day] == nil { result[day] = [] }
            if parts.count == 2, let token = UpNextToken(parts[1]) { result[day]?.append(token) }
        }
        return result
    }

    /// Whether Done for the Day was done on `day`.
    func dayDone(on day: Date) -> Bool {
        let dayText = Self.dayString(day)
        return read(Self.dayDoneKey).contains { $0 == dayText || $0.hasPrefix(dayText + "|") }
    }

    /// Marks `day` done for the day with the lessons it moved (or takes the
    /// mark off), forgetting days before `today`.
    func setDayDone(_ isDone: Bool, on day: Date, moved: [UpNextToken] = [], today: Date) {
        let dayText = Self.dayString(day)
        let todayText = Self.dayString(today)
        var entries = read(Self.dayDoneKey).filter { entry in
            let entryDay = String(entry.prefix { $0 != "|" })
            return entryDay >= todayText && entryDay != dayText
        }
        if isDone { entries += [dayText] + moved.map { dayText + "|" + $0.text } }
        write(Self.dayDoneKey, entries.isEmpty ? nil : entries)
    }
}
