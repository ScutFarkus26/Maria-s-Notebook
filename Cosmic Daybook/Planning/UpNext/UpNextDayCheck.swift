//
//  UpNextDayCheck.swift
//  Cosmic Daybook
//
//  The day check on the Up next strip (plan "One lesson list on Today";
//  Danny, 2026-12-02: "it should account for conflicts"). One notice when
//  the day holds more lessons than the daily limit, and one per conflict:
//  a child in two lessons in the same half of the day, or a lesson at a time
//  she is with a co-teacher or has gone home (Schedules, `AwayDay`). It names
//  the child and what clashes, and moves nothing.
//
//  The limit only stops Up next from adding lessons; lessons Danny planned
//  himself and lessons carried over from an earlier day always stay, so the
//  count here is every lesson on Today's list.
//
//  Plain values in, plain lines out; `UpNextTodayModel.updateDayCheck` reads
//  the store.
//

import CoreData
import Foundation

enum UpNextDayCheck {

    /// One lesson on the day, as the check reads it.
    struct Lesson: Sendable, Equatable {
        let name: String
        /// Upper-cased student IDs.
        var children: [String]
        /// The set time, minutes after midnight; nil without one.
        var start: Int?
        /// Its half: from the set time, else from Up next's pick. Nil when
        /// neither says (a lesson planned for the day with no time), and then
        /// it takes no part in the conflicts.
        var half: ScheduleDayHalf?
        var isGiven = false
    }

    /// The day check's lines, the limit first; empty when nothing is off.
    static func lines(
        lessons: [Lesson], limit: Int, away: AwayDay, name: (String) -> String
    ) -> [String] {
        var lines: [String] = []
        if limit > 0, lessons.count > limit {
            lines.append("\(UpNextWords.count(lessons.count, "lesson")) today\(limitMarker)\(limit).")
        }
        // An absent child is not given anything today, so she clashes with nothing.
        let absent = Set(away.blocks.filter { $0.reason == .absent }.flatMap(\.studentIDs))
        let open = lessons.filter { !$0.isGiven }.map { lesson in
            var here = lesson
            here.children = lesson.children.filter { !absent.contains($0) }
            return here
        }
        lines += doubleBooked(open, name: name)
        lines += awayClashes(open, away: away, name: name)
        return lines
    }

    /// What sets the limit line apart from the clash lines (`isLimitLine`).
    private static let limitMarker = ", your limit is "

    /// Whether `line` is the over-the-limit line rather than a clash (Today's
    /// Needs you card gives them different buttons).
    static func isLimitLine(_ line: String) -> Bool { line.contains(limitMarker) }

    /// "Maya S has two lessons in the morning: Fractions 2 and Style."
    private static func doubleBooked(_ lessons: [Lesson], name: (String) -> String) -> [String] {
        var lines: [String] = []
        for half in ScheduleDayHalf.allCases {
            var byChild: [String: [String]] = [:]
            for lesson in lessons where lesson.half == half {
                for child in Set(lesson.children) { byChild[child, default: []].append(lesson.name) }
            }
            let clashing = byChild.filter { $0.value.count > 1 }
                .map { (name: name($0.key), lessons: $0.value) }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            for entry in clashing {
                let count = entry.lessons.count == 2 ? "two" : "\(entry.lessons.count)"
                lines.append(
                    "\(entry.name) has \(count) lessons in the \(halfWord(half)): "
                        + PresentationSessionSummary.list(entry.lessons) + "."
                )
            }
        }
        return lines
    }

    /// "Ora K is with Morah Devora (Kodesh) during Fractions 2."
    private static func awayClashes(_ lessons: [Lesson], away: AwayDay, name: (String) -> String) -> [String] {
        var lines: [String] = []
        for lesson in lessons {
            let clashes: [AwayClash]
            if let start = lesson.start {
                clashes = away.clashes(children: lesson.children, start: start)
            } else if let half = lesson.half {
                clashes = away.away(children: lesson.children, in: half)
            } else {
                continue
            }
            for clash in clashes where clash.block.reason != .absent {
                let who = PresentationSessionSummary.list(clash.studentIDs.map(name).sorted())
                let plural = clash.studentIDs.count > 1
                switch clash.block.reason {
                case .group:
                    let person = clash.block.personName.trimmingCharacters(in: .whitespaces)
                    let title = clash.block.title.trimmingCharacters(in: .whitespaces)
                    let with = person.isEmpty ? "in another group" : "with \(person)"
                    let what = title.isEmpty ? "" : " (\(title))"
                    lines.append("\(who) \(plural ? "are" : "is") \(with)\(what) during \(lesson.name).")
                case .leavingEarly:
                    lines.append("\(who) \(plural ? "leave" : "leaves") early, before \(lesson.name).")
                case .absent:
                    break
                }
            }
        }
        return lines
    }

    private static func halfWord(_ half: ScheduleDayHalf) -> String {
        half == .morning ? "morning" : "afternoon"
    }
}

extension UpNextTodayModel {

    /// Works out the day check from Today's lessons (every lesson on the
    /// list, given ones included in the count) and today's Schedules.
    /// `lessonName` names a row as the list does; `name` gives a child's
    /// short name from her upper-cased ID.
    func updateDayCheck(
        lessons: [CDLessonAssignment], lessonName: (CDLessonAssignment) -> String, name: (String) -> String?
    ) {
        guard isActive, let loaded else {
            if !dayCheckLines.isEmpty { dayCheckLines = [] }
            return
        }
        let checked = lessons.map { assignment in
            let start = assignment.isPresented ? nil : assignment.setTimeMinute(using: calendar)
            let pickHalf = card(for: assignment)?.pick.half
            let half = start.map { ScheduleDayHalf(minute: $0) }
                ?? pickHalf.map { $0 == .morning ? ScheduleDayHalf.morning : .afternoon }
            return UpNextDayCheck.Lesson(
                name: lessonName(assignment),
                children: AwayDay.keys(assignment.resolvedStudentIDs),
                start: start, half: half, isGiven: assignment.isPresented
            )
        }
        let lines = UpNextDayCheck.lines(
            lessons: checked, limit: loaded.input.settings.dailyLimit, away: loaded.awayToday,
            name: { id in name(id) ?? names[id] ?? names[id.lowercased()] ?? "A child" }
        )
        if lines != dayCheckLines { dayCheckLines = lines }
    }

    /// "2 picks are not on the calendar yet.": picks with no plan behind them,
    /// once this device shows the calendar's picks.
    var unplacedLine: String? {
        guard waitingOnMac == nil else { return nil }
        let count = cards.filter { $0.planObjectID == nil && !$0.pick.isGiven }.count
        guard count > 0 else { return nil }
        return count == 1
            ? "1 pick is not on the calendar yet."
            : "\(count) picks are not on the calendar yet."
    }
}
