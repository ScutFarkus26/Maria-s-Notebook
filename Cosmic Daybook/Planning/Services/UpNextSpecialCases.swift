//
//  UpNextSpecialCases.swift
//  Cosmic Daybook
//
//  The special cases as the planner reads them (plan "Up next in three
//  layers", step 4): `UpNextException.apply` turns the ones in force each
//  day, newer winning a clash, into these values on `UpNextInput`. Pure.
//

import Foundation

/// What the special cases in force on one day ask of one child (plan "Up
/// next in three layers", step 4). They bind only Up next's own picks:
/// Danny's plans and given lessons are never touched, and the basics (fixed
/// blocks, absences, group size, strand order) hold.
nonisolated struct UpNextSpecialCases: Sendable, Hashable {
    /// Move up and move down.
    var moves: [UpNextMove] = []
    /// Subjects she has no lessons in that day (only in on another day, not
    /// on with a subject) → the special case's id.
    var subjectsOff: [UpNextSubject: String] = [:]
    /// At most a number of lessons a week in a subject.
    var weekLimits: [UpNextWeekLimit] = []
    /// Subjects an only in allows that day: it placed the lesson.
    var onlyIn: [UpNextSubject: UpNextOnlyIn] = [:]
}

/// Move up or move down: who goes first among the children due.
nonisolated struct UpNextMove: Sendable, Hashable {
    /// The special case's id (`UpNextException.id`).
    let id: String
    /// Move up; false, move down.
    let up: Bool
    /// The subject it names; nil, any.
    let subject: UpNextSubject?
}

/// At most a number of lessons a calendar week in a subject.
nonisolated struct UpNextWeekLimit: Sendable, Hashable {
    let id: String
    let subject: UpNextSubject
    let most: Int
    /// The calendar week of the day it is read on.
    let week: DateInterval

    func contains(_ day: Date) -> Bool { day >= week.start && day < week.end }
}

/// An only in that allows its subject on the day.
nonisolated struct UpNextOnlyIn: Sendable, Hashable {
    let id: String
    /// "Ruth has Math only on Mondays in the morning", for the Why line.
    let words: String
}

// MARK: - The running list

/// What the special cases ask of one lesson on one day of the running list
/// (`UpNextTimingItem.limits`): only in or not on, for part of the day or
/// all of it, in the lesson's subject, for one of its children.
nonisolated struct UpNextTimingLimit: Sendable, Hashable {
    /// The half of the day it may be given in; nil, not that day.
    let half: ScheduleDayHalf?
    /// "Ruth has Math only on Mondays in the morning", for the quiet note.
    let words: String
}

nonisolated extension UpNextTimingItem {

    /// A special case's words when it keeps the lesson off `day` altogether.
    func specialCaseOff(_ day: UpNextTimingDay) -> String? {
        guard let limit = limits[day.day], limit.half == nil else { return nil }
        return limit.words
    }

    /// A special case's words when it keeps the lesson out of the half of
    /// `day` that `start` falls in.
    func specialCaseHalf(_ day: UpNextTimingDay, start: Int) -> String? {
        guard let limit = limits[day.day], let half = limit.half, half != ScheduleDayHalf(minute: start)
        else { return nil }
        return limit.words
    }
}

nonisolated extension UpNextException {

    /// The halves of `day` an only in or a not on with a subject leaves its
    /// subject in, on a day it is in force: none on a day only in doesn't
    /// name or not on takes whole; one for a half; both otherwise.
    func allowedHalves(on day: Date, calendar: Calendar) -> Set<ScheduleDayHalf> {
        let both = Set(ScheduleDayHalf.allCases)
        let half = part.half.flatMap { ScheduleDayHalf(rawValue: $0.rawValue) }
        switch kind {
        case .onlyIn:
            guard allowsDay(calendar.component(.weekday, from: day)) else { return [] }
            return half.map { [$0] } ?? both
        case .notOn:
            guard subject != nil else { return both }
            return half.map { both.subtracting([$0]) } ?? []
        case .unavailable, .keepApart, .keepWith, .twoInHalf, .pauseSubject, .moveUp, .moveDown, .atMostPerWeek:
            return both
        }
    }
}
