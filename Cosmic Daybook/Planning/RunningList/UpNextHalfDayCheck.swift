//
//  UpNextHalfDayCheck.swift
//  Cosmic Daybook
//
//  Up next gives a child at most one lesson in the morning and one in the
//  afternoon by itself (`UpNextTiming`). When Danny asks for a lesson that
//  gives her two in one half (a pin on the running list, Plan a lesson, or
//  the same over MCP), he is told and asked first (Danny, 2026-12-11: "No
//  student should have two in the morning or two in the afternoon unless I
//  specifically ask for the lesson, in which case I should be warned and I
//  should confirm").
//

import Foundation

nonisolated enum UpNextHalfDayCheck {

    /// "Tzofia already has Homophones this morning. Give her Fractions this
    /// morning too?", when the row gives a child a second lesson in its half
    /// of its day; nil when it doesn't.
    static func question(for token: UpNextToken, in list: UpNextRunningList) -> String? {
        guard let row = list.rows.first(where: { $0.token == token }), let day = row.timed.dayIndex,
              !row.isWholeClass else { return nil }
        let half = ScheduleDayHalf(minute: row.timed.start)
        // A whole-class lesson isn't a child's lesson in the half (Danny, 2026-12-16).
        let others = list.rows.filter { other in
            other.token != token && other.timed.dayIndex == day && !other.isWholeClass
                && ScheduleDayHalf(minute: other.timed.start) == half
        }
        // A child an exception allows two in this half of the day isn't asked about.
        let allowed = list.days.indices.contains(day) ? list.days[day].mayDoubleUp[half] ?? [] : []
        var lines: [String] = []
        var who: [String] = []
        for child in row.children where !allowed.contains(child.uppercased()) {
            let theirs = others.filter { $0.children.contains(child) }.map(\.lessonName)
            guard !theirs.isEmpty else { continue }
            let name = list.names[child] ?? "A child"
            who.append(name)
            lines.append("\(name) already has \(PresentationSessionSummary.list(theirs)) \(when(half, day: day)).")
        }
        guard !lines.isEmpty else { return nil }
        let them = who.count == 1 ? "her" : "them"
        return lines.joined(separator: " ") + " Give \(them) \(row.lessonName) \(when(half, day: day)) too?"
    }

    /// "this morning", or "that afternoon" on a later day.
    private static func when(_ half: ScheduleDayHalf, day: Int) -> String {
        "\(day == 0 ? "this" : "that") \(half == .morning ? "morning" : "afternoon")"
    }

    /// For a lesson planned on a day: "Tzofia already has Homophones and
    /// Fractions that day, so this gives her two in one half. Plan it
    /// anyway?", when a child already has two of Danny's plans that day.
    static func question(
        planning lessonName: String, children: [String], plansThatDay: [(lessonName: String, children: Set<String>)],
        names: [String: String], allowed: Set<String> = []
    ) -> String? {
        var lines: [String] = []
        for child in children where !allowed.contains(child.uppercased()) {
            let theirs = plansThatDay.filter { $0.children.contains(child) }.map(\.lessonName)
            guard theirs.count >= 2 else { continue }
            let name = names[child] ?? "A child"
            lines.append("\(name) already has \(PresentationSessionSummary.list(theirs)) that day.")
        }
        guard !lines.isEmpty else { return nil }
        return lines.joined(separator: " ") + " \(lessonName) would make two in one half of the day. Plan it anyway?"
    }
}
