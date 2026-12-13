//
//  UpNextTryIt.swift
//  Cosmic Daybook
//
//  What a change to How it plans would do (plan "Up next rules in Settings",
//  step 5): the changed settings in plain lines, and the next school day
//  planned with the old settings and the new, compared: how many lessons,
//  how many children miss out, and a few lines of what moves. Pure.
//

import Foundation

nonisolated enum UpNextTryIt {

    struct Comparison: Sendable, Equatable {
        var lessonsBefore = 0
        var lessonsAfter = 0
        var missingBefore = 0
        var missingAfter = 0
        /// "Fractions 2 splits: 3 and 2", "Avital's Volcanoes waits", at most `maxMoves`.
        var moves: [String] = []
    }

    static let maxMoves = 4

    /// Who the day is for: the line's children, those absent, and the names to show.
    struct Roster: Sendable {
        var children: [String]
        var absent: Set<String> = []
        var names: [String: String] = [:]
        var lessons: [String: String] = [:]
    }

    /// The day `before` and `after` planned for, compared.
    static func compare(before: UpNextDay, after: UpNextDay, roster: Roster) -> Comparison {
        func missing(_ day: UpNextDay) -> Int {
            let had = Set(day.picks.flatMap(\.children))
            return roster.children.filter { !had.contains($0) && !roster.absent.contains($0) }.count
        }
        var result = Comparison(
            lessonsBefore: before.picks.count, lessonsAfter: after.picks.count,
            missingBefore: missing(before), missingAfter: missing(after)
        )
        let old = Dictionary(grouping: before.picks, by: \.lessonID)
        let new = Dictionary(grouping: after.picks, by: \.lessonID)
        let ordered = Set(old.keys).union(new.keys)
            .sorted { (roster.lessons[$0] ?? $0) < (roster.lessons[$1] ?? $1) }
        let moves = ordered.flatMap { lessonID in
            movesFor(lessonID, was: old[lessonID] ?? [], now: new[lessonID] ?? [], roster: roster)
        }
        result.moves = Array(moves.prefix(maxMoves))
        if moves.count > maxMoves { result.moves.append("and \(moves.count - maxMoves) more") }
        return result
    }

    private static func movesFor(
        _ lessonID: String, was: [UpNextPick], now: [UpNextPick], roster: Roster
    ) -> [String] {
        let title = roster.lessons[lessonID] ?? "A lesson"
        let name = { (id: String) in roster.names[id] ?? "A child" }
        let wasWho = Set(was.flatMap(\.children))
        let nowWho = Set(now.flatMap(\.children))
        if now.isEmpty { return ["\(title) waits for another day"] }
        if was.isEmpty {
            let who = nowWho.count == 1 ? name(nowWho.first ?? "") : "\(nowWho.count) children"
            return ["\(title) comes in (\(who))"]
        }
        if now.count != was.count {
            let sizes = now.map { String($0.children.count) }
            return ["\(title) " + (now.count > 1 ? "splits: \(sizes.joined(separator: " and "))"
                                              : "goes as one group of \(sizes[0])")]
        }
        guard wasWho != nowWho else { return [] }
        return wasWho.subtracting(nowWho).sorted().map { "\(name($0))'s \(title) waits" }
            + nowWho.subtracting(wasWho).sorted().map { "\(name($0)) joins \(title)" }
    }
}

nonisolated extension UpNextSettings {

    /// What changed from `old`, one plain line each ("Largest group 5 → 4").
    func changes(from old: UpNextSettings) -> [String] {
        var lines: [String] = []
        func number(_ title: String, _ was: Int, _ now: Int, _ unit: String = "") {
            if was != now { lines.append("\(title) \(was)\(unit) → \(now)\(unit)") }
        }
        func onOff(_ title: String, _ was: Bool, _ now: Bool) {
            if was != now { lines.append("\(title): \(now ? "on" : "off")") }
        }
        if old.activeLeadOrder != activeLeadOrder { lines.append("Who goes first: a new order") }
        number("A strand untouched for", old.untouchedSchoolDays, untouchedSchoolDays, " school days")
        onOff("No child more than \(childLimitDays) school days without a lesson", old.childLimitOn, childLimitOn)
        if childLimitOn, old.childLimitOn { number("Days without a lesson", old.childLimitDays, childLimitDays) }
        onOff("No strand waits more than \(strandLimitWeeks) weeks", old.strandLimitOn, strandLimitOn)
        if strandLimitOn, old.strandLimitOn { number("Strand wait", old.strandLimitWeeks, strandLimitWeeks, " weeks") }
        onOff("Practice before the next lesson", old.practiceFirst, practiceFirst)
        number("Practice untouched", old.practiceStaleDays, practiceStaleDays, " days")
        onOff("Wait for prerequisites", old.usePrerequisites, usePrerequisites)
        number("Best size from", old.bestGroupFrom, bestGroupFrom)
        number("Largest group", old.largestGroup, largestGroup)
        number("Hold a lone child", old.waitForGroupDays, waitForGroupDays, " school days")
        number("Big subjects as one group when due for", old.bigGroupShare, bigGroupShare, "%")
        onOff("One lesson a half day", old.onePerHalf, onePerHalf)
        onOff("Second lesson in another subject", old.secondOtherSubject, secondOtherSubject)
        onOff("Ask before two in one half", old.warnTwoInHalf, warnTwoInHalf)
        number("Wait for absent children", old.postpones, postpones, " school days")
        number("Group waits for not ready", old.groupWaitsDays, groupWaitsDays, " days")
        number("Ask after not ready", old.notReadyFlag, notReadyFlag, " times")
        if old.adolescentSubjects != adolescentSubjects {
            lines.append("Adolescent subjects: " + adolescentSubjects.sorted().map(\.title).joined(separator: ", "))
        }
        if (old.adolescentStart, old.adolescentLength, old.adolescentDays)
            != (adolescentStart, adolescentLength, adolescentDays) {
            lines.append("Adolescents' default time")
        }
        if UpNextSubject.allCases.contains(where: { old.mode($0) != mode($0) }) {
            lines.append("How a subject is planned")
        }
        return lines
    }
}
