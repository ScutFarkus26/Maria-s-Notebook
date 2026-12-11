// TodayNeedsYou.swift
// What Today's "Needs you" card lists (plan "Today in two halves", step 1):
// everything the Up next strip and the "Before you go" line used to show,
// one row each, with a count and one button that opens the screen that
// fixes it. The card hides when there is nothing.
//
// Up next's questions (Not ready twice) and Not today keep their own small
// rows with their own buttons; the card counts them too. Nothing here reads
// Core Data or the clock: Today hands in what it already has.

import Foundation

enum TodayNeedsYou {

    /// Where a row's button goes.
    enum Action: Equatable, Sendable {
        /// "Before you go": the end-of-day sweep.
        case sweep
        /// Up next's Week grid, where a clash, the day's limit or a missing
        /// strand is fixed.
        case weekGrid
        /// Clears a one-off line (Up next's last message).
        case dismissMessage
    }

    /// How a row looks: a warning to act on, or a note to read.
    enum Kind: Equatable, Sendable {
        case warning, note
    }

    /// One row of the card.
    struct Row: Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        /// A second line: the clashes, one per line, or what the count is made of.
        var detail: String?
        var button: String?
        var action: Action?
        var kind: Kind = .warning
    }

    /// The children with no strand in one subject.
    struct NoStrand: Equatable, Sendable {
        let subject: String
        /// Upper-cased student IDs.
        let children: Set<String>
    }

    /// What the card reads, from Today's view model and Up next.
    struct Input: Equatable, Sendable {
        /// Unanswered lessons from earlier days.
        var unansweredEarlier = 0
        /// Unanswered lessons from today, counted from 3 PM (`TodaySweepCount.shown`).
        var unansweredToday = 0
        /// The day check: over the limit, double-booked children, Schedules clashes.
        var dayCheckLines: [String] = []
        /// Children with no strand, by subject title.
        var noStrand: [NoStrand] = []
        /// "2 picks are not on the calendar yet."
        var unplacedLine: String?
        /// On iPhone and iPad before the Mac has added today's picks.
        var waitingOnMac: String?
        /// A sentence after an Up next button, or a failure.
        var message: String?
    }

    /// The card's rows, most pressing first.
    static func rows(_ input: Input) -> [Row] {
        var rows: [Row] = []
        let unanswered = input.unansweredEarlier + input.unansweredToday
        if unanswered > 0 {
            rows.append(Row(
                id: "unanswered",
                title: "\(UpNextWords.count(unanswered, "lesson", "lessons")) not answered",
                detail: unansweredDetail(earlier: input.unansweredEarlier, today: input.unansweredToday),
                button: "Answer", action: .sweep
            ))
        }
        let limit = input.dayCheckLines.filter(UpNextDayCheck.isLimitLine)
        let clashes = input.dayCheckLines.filter { !UpNextDayCheck.isLimitLine($0) }
        for line in limit {
            rows.append(Row(id: "limit", title: line, button: "Trim", action: .weekGrid))
        }
        if !clashes.isEmpty {
            rows.append(Row(
                id: "clashes",
                title: clashes.count == 1 ? "1 clash" : "\(clashes.count) clashes",
                detail: clashes.joined(separator: "\n"),
                button: "Fix", action: .weekGrid
            ))
        }
        if let noStrand = noStrandRow(input.noStrand) { rows.append(noStrand) }
        if let unplaced = input.unplacedLine {
            rows.append(Row(id: "unplaced", title: unplaced, button: "Week grid", action: .weekGrid))
        }
        if let waiting = input.waitingOnMac {
            rows.append(Row(id: "waitingOnMac", title: waiting, kind: .note))
        }
        if let message = input.message {
            rows.append(Row(id: "message", title: message, button: "OK", action: .dismissMessage, kind: .note))
        }
        return rows
    }

    /// "From Tuesday and earlier: 6 · today: 2", or nil when it is all one kind.
    static func unansweredDetail(earlier: Int, today: Int) -> String? {
        switch (earlier > 0, today > 0) {
        case (true, true): "\(earlier) from earlier days, \(today) from today"
        case (true, false): "From earlier days"
        case (false, true): "From today"
        case (false, false): nil
        }
    }

    /// "9 children with no strand in Math or Geometry".
    static func noStrandRow(_ noStrand: [NoStrand]) -> Row? {
        let subjects = noStrand.filter { !$0.children.isEmpty }
        guard !subjects.isEmpty else { return nil }
        let children = subjects.reduce(into: Set<String>()) { $0.formUnion($1.children) }
        let names = subjects.map(\.subject)
        let joined = names.count <= 1
            ? names.joined()
            : names.dropLast().joined(separator: ", ") + " or " + (names.last ?? "")
        return Row(
            id: "noStrand",
            title: "\(UpNextWords.count(children.count, "child", "children")) with no strand in \(joined)",
            detail: "They're skipped there until you pick one.",
            button: "Pick", action: .weekGrid
        )
    }

    /// The number the card's heading shows: its rows, Up next's questions,
    /// and one for Not today when anyone is in it.
    static func count(rows: [Row], flags: Int, notToday: Int) -> Int {
        rows.filter { $0.kind == .warning }.count + flags + (notToday > 0 ? 1 : 0)
    }
}
