//
//  UpNextDayCheck.swift
//  Cosmic Daybook
//
//  The day check on the Up next strip (plan "One lesson list on Today";
//  Danny, 2026-12-02: "it should account for conflicts"). One notice when
//  lessons on today's calendar don't fit before clean-up (time is the only
//  limit since 2026-12-11), and one per conflict:
//  a child in two lessons in the same half of the day, or a lesson at a time
//  she is with a co-teacher or has gone home (Schedules, `AwayDay`). It names
//  the child and what clashes, and moves nothing.
//
//  Up next only adds what fits; lessons Danny planned himself and lessons
//  carried over from an earlier day always stay, so those are what can run
//  past clean-up (`UpNextTodayModel.countNotFitting`).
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
        /// For the whole class: not a child's lesson in its half, so it
        /// doubles nobody up (Danny, 2026-12-16).
        var isWholeClass = false
    }

    /// The day check's lines, the time line first; empty when nothing is off.
    /// `notFitting` counts today's lessons that don't fit before clean-up.
    static func lines(
        lessons: [Lesson], notFitting: Int, away: AwayDay, name: (String) -> String
    ) -> [String] {
        var lines: [String] = []
        if notFitting > 0 {
            lines.append(notFitting == 1
                ? "1 of today's lessons doesn't fit\(timeMarker)"
                : "\(notFitting) of today's lessons don't fit\(timeMarker)")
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

    /// What sets the time line apart from the clash lines (`isTimeLine`).
    private static let timeMarker = " before clean-up."

    /// Whether `line` is the doesn't-fit line rather than a clash (Today's
    /// Needs you card gives them different buttons).
    static func isTimeLine(_ line: String) -> Bool { line.hasSuffix(timeMarker) }

    /// "Maya S has two lessons in the morning: Fractions 2 and Style."
    private static func doubleBooked(_ lessons: [Lesson], name: (String) -> String) -> [String] {
        var lines: [String] = []
        for half in ScheduleDayHalf.allCases {
            var byChild: [String: [String]] = [:]
            for lesson in lessons where lesson.half == half && !lesson.isWholeClass {
                for child in Set(lesson.children) { byChild[child, default: []].append(lesson.name) }
            }
            var clashing = byChild.filter { $0.value.count > 1 }
                .map { (name: name($0.key), lessons: $0.value) }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            // One lesson in many children's clashes (a whole-class lesson
            // in a half they each already have one): one line for them all,
            // not one a child (2026-12-16: fifteen lines for one 3:15 lesson).
            while let shared = sharedClash(clashing) {
                let count = clashing.count { $0.lessons.contains(shared) }
                lines.append(
                    "\(count) children have \(shared) and another lesson in the \(halfWord(half))."
                )
                clashing.removeAll { $0.lessons.contains(shared) }
            }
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

    /// How many children share one clash before they get one line together.
    static let sharedClashLine = 3

    /// The lesson that the most of `clashing` have in common, when at least
    /// `sharedClashLine` of them do.
    private static func sharedClash(_ clashing: [(name: String, lessons: [String])]) -> String? {
        var counts: [String: Int] = [:]
        for entry in clashing {
            for lesson in Set(entry.lessons) { counts[lesson, default: 0] += 1 }
        }
        return counts.filter { $0.value >= sharedClashLine }
            .max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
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
        let classLine = loaded.input.children.filter { !$0.isAdolescent }.map(\.id)
        let checked = lessons.map { assignment in
            let start = assignment.isPresented ? nil : assignment.setTimeMinute(using: calendar)
            let pickHalf = card(for: assignment)?.pick.half
            let half = start.map { ScheduleDayHalf(minute: $0) }
                ?? pickHalf.map { $0 == .morning ? ScheduleDayHalf.morning : .afternoon }
            let children = AwayDay.keys(assignment.resolvedStudentIDs)
            return UpNextDayCheck.Lesson(
                name: lessonName(assignment),
                children: children,
                start: start, half: half, isGiven: assignment.isPresented,
                isWholeClass: card(for: assignment)?.pick.isWholeClass == true
                    || UpNextRunningListBuilder.isWholeClass(children, line: classLine)
            )
        }
        let lines = UpNextDayCheck.lines(
            lessons: checked, notFitting: notFittingToday, away: loaded.awayToday,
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
