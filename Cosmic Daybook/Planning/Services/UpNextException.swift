//
//  UpNextException.swift
//  Cosmic Daybook
//
//  Exceptions (Settings › Up next › Exceptions; plan "Up next rules in
//  Settings", step 3): special cases that beat Up next's rules until they
//  end. Five kinds: a child isn't available (a weekday or a date, the
//  morning, the afternoon or all day), two kept apart, two kept together, a
//  child may have two lessons in one half day, a subject paused for her.
//  Each lasts one day, every week (until turned off) or until a date.
//
//  Pure values. The loader turns the ones in force into the planner's own
//  inputs (`apply`): not available → absent or away, pause → resting,
//  apart or together → pairs; two in a half day reaches the timing rule
//  (`UpNextTimingDay.mayDoubleUp`). Kept as Up next marks
//  (`UpNextLedger+Exceptions`), so no schema change.
//

import Foundation

nonisolated struct UpNextException: Sendable, Hashable, Codable, Identifiable {
    enum Kind: String, Sendable, Hashable, Codable, CaseIterable {
        case unavailable, keepApart, keepWith, twoInHalf, pauseSubject
        // Plan "Up next in three layers", step 2. An older build can't read
        // an entry of these kinds and keeps it untouched.
        case moveUp, moveDown, onlyIn, notOn, atMostPerWeek

        var title: String {
            switch self {
            case .unavailable: "isn't available"
            case .keepApart: "keep apart from"
            case .keepWith: "keep with"
            case .twoInHalf: "may have 2 in a half day"
            case .pauseSubject: "pause a subject"
            case .moveUp: "move up"
            case .moveDown: "move down"
            case .onlyIn: "only in"
            case .notOn: "not on"
            case .atMostPerWeek: "at most a number a week"
            }
        }

        /// Two children (apart, with) rather than one.
        var isPair: Bool { self == .keepApart || self == .keepWith }
        /// Only in may name several children; the rest one (or a pair).
        var allowsSeveral: Bool { self == .onlyIn }
        /// Kinds a subject belongs to: required for pause, only in and at most; optional for move up, move down and not on.
        var takesSubject: Bool {
            [.pauseSubject, .moveUp, .moveDown, .onlyIn, .notOn, .atMostPerWeek].contains(self)
        }
        var needsSubject: Bool { self == .pauseSubject || self == .onlyIn || self == .atMostPerWeek }
        /// Kinds a part of the day and weekdays belong to.
        var takesDays: Bool { [.unavailable, .twoInHalf, .onlyIn, .notOn].contains(self) }
    }

    /// Ends on its own when the app can see the goal is met (plan "Up next
    /// in three layers", step 5).
    enum EndsWhen: String, Sendable, Hashable, Codable, CaseIterable {
        /// She reaches her group's place in the strand (move up, two in a half day).
        case caughtUp
        /// `lessonID` is given to her.
        case lessonGiven
        /// She masters `lessonID`.
        case mastered
        /// Her open practice is caught up.
        case practiceCaughtUp
        /// `workID` is finished.
        case workFinished
        /// Attendance shows her present again (isn't available).
        case backInSchool

        var title: String {
            switch self {
            case .caughtUp: "she catches up with her group"
            case .lessonGiven: "the lesson is given"
            case .mastered: "she masters the lesson"
            case .practiceCaughtUp: "her practice is caught up"
            case .workFinished: "the work is finished"
            case .backInSchool: "she's back in school"
            }
        }

        /// The ends that fit a kind.
        static func choices(for kind: Kind) -> [EndsWhen] {
            switch kind {
            case .moveUp, .twoInHalf: [.caughtUp, .lessonGiven, .mastered, .practiceCaughtUp]
            case .unavailable: [.backInSchool]
            case .pauseSubject, .atMostPerWeek, .moveDown: [.lessonGiven, .mastered, .practiceCaughtUp, .workFinished]
            case .onlyIn, .notOn, .keepApart, .keepWith: []
            }
        }
    }

    enum Span: String, Sendable, Hashable, Codable, CaseIterable {
        case oneDay, everyWeek, untilDate

        var title: String {
            switch self {
            case .oneDay: "one day"
            case .everyWeek: "every week"
            case .untilDate: "until a date"
            }
        }
    }

    enum Part: String, Sendable, Hashable, Codable, CaseIterable {
        case allDay, morning, afternoon

        var title: String {
            switch self {
            case .allDay: "all day"
            case .morning: "morning"
            case .afternoon: "afternoon"
            }
        }

        var half: UpNextHalf? {
            switch self {
            case .allDay: nil
            case .morning: .morning
            case .afternoon: .afternoon
            }
        }
    }

    var id: String = UUID().uuidString
    var kind: Kind
    /// The child (and, for a pair, the other child): student ids.
    var children: [String]
    var span: Span = .everyWeek
    /// Every week: the weekday it falls on (1 Sunday … 7 Saturday), or nil for every day.
    var weekday: Int?
    /// One day: the day (yyyy-MM-dd).
    var day: String?
    /// Until a date: the last day it holds (yyyy-MM-dd).
    var until: String?
    /// Until a date: the first day it holds (yyyy-MM-dd), nil for from now.
    /// Optional, so entries saved before it read as before.
    var from: String?
    var part: Part = .allDay
    /// Pause a subject: which.
    var subject: UpNextSubject?
    /// A few words of why ("dentist"), as Danny typed or said them.
    var note: String?
    /// Added by Claude from Danny's note (`up_next_exceptions`).
    var fromNote = false
    /// Turned off: the last day it held (yyyy-MM-dd).
    var endedOn: String?

    // Plan "Up next in three layers". Every field below is optional, so an
    // entry saved before reads as before; an older build that saves an
    // entry again drops them (it then reads as an ordinary case).

    /// Only in / not on: the weekdays (1 Sunday … 7 Saturday); nil, every day.
    var weekdays: [Int]?
    /// At most a number a week: how many lessons in `subject`.
    var perWeek: Int?
    /// Ends on its own when this is met.
    var endsWhen: EndsWhen?
    /// The lesson for `lessonGiven` and `mastered`.
    var lessonID: String?
    /// The work for `workFinished`.
    var workID: String?
    /// Why it ended on its own: "Ruth caught up Jan 6".
    var endedReason: String?
    /// When it was added (or a suggestion taken): the newer of two that clash wins.
    var addedAt: Date?
    /// The day "Still need these?" was last answered Keep (yyyy-MM-dd), or
    /// the day this build first read an entry saved without `addedAt`.
    var keptOn: String?

    /// Added by the assistant (`fromNote`, the flag `up_next_exceptions` has always set).
    var isFromAssistant: Bool { fromNote }

    /// The weekdays it names: `weekdays`, else its one `weekday`, else nil (every day).
    var days: [Int]? {
        if let weekdays, !weekdays.isEmpty { return weekdays.sorted() }
        return weekday.map { [$0] }
    }

    // MARK: When it holds

    /// The last day it holds, if it ends: its one day, its until date, or the day it was turned off.
    var lastDay: String? {
        let ends = [endedOn, span == .oneDay ? day : nil, span == .untilDate ? until : nil].compactMap { $0 }
        return ends.min()
    }

    /// Whether it holds on `day` (yyyy-MM-dd, with its weekday).
    func holds(on stamp: String, weekday dayOfWeek: Int) -> Bool {
        if let last = lastDay, stamp > last { return false }
        if span == .untilDate, let from, stamp < from { return false }
        switch span {
        case .oneDay:
            return day == stamp
        case .everyWeek, .untilDate:
            // Only in limits a subject to its days, so it holds every day.
            guard kind != .onlyIn, kind.takesDays, let days else { return true }
            return days.contains(dayOfWeek)
        }
    }

    /// Only in: whether `weekday` is one of its days (none named: every day).
    func allowsDay(_ dayOfWeek: Int) -> Bool { days?.contains(dayOfWeek) ?? true }

    func holds(on date: Date, calendar: Calendar) -> Bool {
        holds(on: UpNextLedger.dayString(date, calendar: calendar), weekday: calendar.component(.weekday, from: date))
    }

    /// Ended before `today`: listed for 30 days with Turn back on.
    func hasEnded(before today: Date, calendar: Calendar) -> Bool {
        guard let last = lastDay else { return false }
        return last < UpNextLedger.dayString(today, calendar: calendar)
    }

    /// Ended more than 30 days before `today`: no longer listed.
    func isLetGo(on today: Date, calendar: Calendar) -> Bool {
        guard let last = lastDay, let ended = UpNextLedger.day(from: last, calendar: calendar),
              let cutoff = calendar.date(byAdding: .day, value: -30, to: calendar.startOfDay(for: today))
        else { return false }
        return ended < cutoff
    }

    /// This exception turned back on: ongoing again from today. Nil when
    /// it can't be without asking when (see the end).
    func turnedBackOn(today: Date = Date(), calendar: Calendar = AppCalendar.shared) -> UpNextException? {
        var copy = self
        copy.endedOn = nil
        // Turned back on, it stays until turned off: its goal was met once.
        copy.endedReason = nil
        copy.endsWhen = nil
        copy.lessonID = nil
        copy.workID = nil
        let todayStamp = UpNextLedger.dayString(today, calendar: calendar)
        // Its own end still ahead (turned off early): just on again.
        if let last = copy.lastDay, last >= todayStamp { return copy }
        if copy.lastDay == nil { return copy }
        // Its date has passed: it goes on every week. A child out or allowed
        // two needs a weekday for that (else she'd be out every day): one
        // with none, or a one-day one, goes back to Danny to say when.
        if kind == .unavailable || kind == .twoInHalf {
            guard span == .untilDate, copy.days != nil else { return nil }
        }
        (copy.span, copy.day, copy.until, copy.from) = (.everyWeek, nil, nil, nil)
        return copy
    }

    var isComplete: Bool {
        let people = Set(children)
        if kind.isPair {
            guard people.count == 2 else { return false }
        } else if kind.allowsSeveral {
            guard !people.isEmpty, people.count == children.count else { return false }
        } else {
            guard people.count == 1 else { return false }
        }
        if kind.needsSubject, subject == nil { return false }
        if kind == .onlyIn, days == nil, part == .allDay { return false }
        if kind == .notOn, days == nil, part == .allDay { return false }
        if kind == .atMostPerWeek, (perWeek ?? 0) < 1 { return false }
        if let endsWhen, !EndsWhen.choices(for: kind).contains(endsWhen) { return false }
        if endsWhen == .lessonGiven || endsWhen == .mastered, lessonID == nil { return false }
        if endsWhen == .workFinished, workID == nil { return false }
        if span == .oneDay, day == nil { return false }
        if span == .untilDate, until == nil { return false }
        if span == .untilDate, let from, let until, from > until { return false }
        return true
    }

    /// The exception as it is saved: the fields its kind and span don't use
    /// cleared, two in a half day in the morning unless it says the
    /// afternoon, the note trimmed. The builder and `up_next_exceptions`
    /// both save through this.
    func normalized() -> UpNextException {
        var copy = self
        if copy.span != .oneDay { copy.day = nil }
        if copy.span != .untilDate { copy.until = nil; copy.from = nil }
        if !copy.kind.takesSubject { copy.subject = nil }
        if !copy.kind.takesDays {
            copy.weekday = nil
            copy.part = .allDay
        }
        if copy.kind == .onlyIn || copy.kind == .notOn {
            // Several weekdays live in `weekdays`; one is kept there too.
            if let days = copy.days { copy.weekdays = Array(Set(days.filter { (1...7).contains($0) })).sorted() }
            copy.weekday = nil
            if copy.weekdays?.isEmpty == true { copy.weekdays = nil }
        } else {
            copy.weekdays = nil
        }
        if copy.kind == .atMostPerWeek {
            copy.perWeek = copy.perWeek.map { min(max($0, 1), 10) }
        } else {
            copy.perWeek = nil
        }
        if let ends = copy.endsWhen, !EndsWhen.choices(for: copy.kind).contains(ends) { copy.endsWhen = nil }
        if copy.endsWhen != .lessonGiven && copy.endsWhen != .mastered { copy.lessonID = nil }
        if copy.endsWhen != .workFinished { copy.workID = nil }
        if copy.kind == .twoInHalf, copy.part == .allDay { copy.part = .morning }
        if !copy.kind.isPair && !copy.kind.allowsSeveral { copy.children = Array(copy.children.prefix(1)) }
        copy.children = copy.children.filter { !$0.isEmpty }
        var seen = Set<String>()
        copy.children = copy.children.filter { seen.insert($0.uppercased()).inserted }
        let note = copy.note?.trimmingCharacters(in: .whitespaces) ?? ""
        copy.note = note.isEmpty ? nil : note
        return copy
    }

    /// Two in a half day: whether it allows the second lesson in `half`
    /// (an older one saved for all day counts as the morning, as its words say).
    func allowsTwo(in half: ScheduleDayHalf) -> Bool {
        kind == .twoInHalf && (part == .afternoon ? ScheduleDayHalf.afternoon : .morning) == half
    }

    // MARK: Entering the planner

    /// Puts the exceptions that hold on the line's days into its input.
    static func apply(_ exceptions: [UpNextException], to input: inout UpNextInput, calendar: Calendar) {
        let known = Dictionary(input.children.map { ($0.id.uppercased(), $0.id) }, uniquingKeysWith: { one, _ in one })
        func id(_ child: String) -> String? { known[child.uppercased()] }
        for exception in exceptions {
            let children = exception.children.compactMap(id)
            guard children.count == exception.children.count, !children.isEmpty else { continue }
            switch exception.kind {
            case .unavailable:
                for day in [input.today] + input.upcomingSchoolDays where exception.holds(on: day, calendar: calendar) {
                    if let half = exception.part.half {
                        input.away[day, default: [:]][half, default: []].formUnion(children)
                    } else {
                        input.absent[day, default: []].formUnion(children)
                    }
                }
            case .pauseSubject:
                guard let subject = exception.subject, exception.holds(on: input.today, calendar: calendar)
                else { continue }
                input.resting[children[0], default: []].insert(subject)
            case .keepApart, .keepWith:
                guard children.count == 2, exception.holds(on: input.today, calendar: calendar) else { continue }
                let pair = UpNextPair(exception.kind == .keepApart ? .apart : .together, children[0], children[1])
                input.pairs.removeAll { $0.key == pair.key }
                input.pairs.append(pair)
            case .twoInHalf:
                for day in [input.today] + input.upcomingSchoolDays where exception.holds(on: day, calendar: calendar) {
                    input.mayDoubleUp[day, default: []].formUnion(children.map { $0.uppercased() })
                }
            case .moveUp, .moveDown, .onlyIn, .notOn, .atMostPerWeek:
                continue
            }
        }
    }

    /// The children an exception lets have two in one half day on `day`, in
    /// either half (upper-cased ids): for an ask that doesn't know the half.
    static func mayDoubleUp(_ exceptions: [UpNextException], on day: Date, calendar: Calendar) -> Set<String> {
        Set(exceptions.filter { $0.kind == .twoInHalf && $0.holds(on: day, calendar: calendar) }
            .flatMap(\.children).map { $0.uppercased() })
    }

    /// The children an exception lets have two lessons in `half` of `day` (upper-cased ids).
    static func mayDoubleUp(
        _ exceptions: [UpNextException], on day: Date, in half: ScheduleDayHalf, calendar: Calendar
    ) -> Set<String> {
        Set(exceptions.filter { $0.allowsTwo(in: half) && $0.holds(on: day, calendar: calendar) }
            .flatMap(\.children).map { $0.uppercased() })
    }
}
