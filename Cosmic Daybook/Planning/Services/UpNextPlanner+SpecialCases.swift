//
//  UpNextPlanner+SpecialCases.swift
//  Cosmic Daybook
//
//  The special cases in the planner (plan "Up next in three layers", step
//  4), read from `UpNextInput.specialCases` for the day being planned:
//  - Move up: she goes first among the children due, after the safety
//    limit; with a subject, only when she has a lesson in it, and she takes
//    that subject first. Move down: she goes last; with a subject, she takes
//    that subject last.
//  - Only in, not on (all day): no lessons in the subject on the other
//    days; for a half of the day the timing rule places it
//    (`UpNextTimingDays.limits`).
//  - At most a number a week: once she has that many in the subject this
//    calendar week (given, planned and picked), no more are offered.
//  They bind only Up next's own picks: Danny's plans, given lessons, group
//  size, strand order, absences and fixed blocks are never touched. With
//  none in force the planner plans exactly as without them.
//

import Foundation

nonisolated extension UpNextPlanner {

    /// The special cases in force for her on the day, if any.
    func specialCases(_ child: String, on date: Date) -> UpNextSpecialCases? {
        input.specialCases[date]?[child]
    }

    /// Whether a special case keeps her from any lesson in the subject on
    /// the day: only in on another day, not on, or her week's limit reached.
    func isBarred(child: String, subject: UpNextSubject, on date: Date) -> Bool {
        guard let cases = specialCases(child, on: date) else { return false }
        if cases.subjectsOff[subject] != nil { return true }
        return cases.weekLimits.contains { limit in
            limit.subject == subject && lessonsThisWeek(child: child, limit: limit, on: date) >= limit.most
        }
    }

    /// Her lessons in the limit's subject in its week: given, planned for
    /// the days up to `date` and picked (all in `subjectDays`), and Danny's
    /// plans for the week's later days.
    func lessonsThisWeek(child: String, limit: UpNextWeekLimit, on date: Date) -> Int {
        let had = (subjectDays[child]?[limit.subject] ?? []).filter(limit.contains).count
        let later = input.plans.filter { plan in
            plan.day > date && limit.contains(plan.day) && plan.children.contains(child)
                && subject(of: plan) == limit.subject
        }.count
        return had + later
    }

    // MARK: Move up, move down

    /// 1 when a move up puts her first today, -1 when a move down puts her
    /// last, else 0. A move up in a subject counts only when she has a
    /// lesson in it today; a move down in a subject leaves her place alone.
    func moveRank(_ child: String, options: [String: [Candidate]], on date: Date) -> Int {
        guard let moves = specialCases(child, on: date)?.moves, !moves.isEmpty else { return 0 }
        let mine = options[child] ?? []
        if moveUp(child, options: mine, on: date) != nil { return 1 }
        return moves.contains { !$0.up && $0.subject == nil } ? -1 : 0
    }

    /// The move up that puts her first today, if one does.
    func moveUp(_ child: String, options: [Candidate], on date: Date) -> UpNextMove? {
        specialCases(child, on: date)?.moves.first { move in
            move.up && (move.subject.map { subject in options.contains { $0.subject == subject } } ?? true)
        }
    }

    /// Her options with a move up's subject first and a move down's last:
    /// only the moved-up subject's lessons when she has any, else all but the
    /// moved-down subject's when anything else is left.
    func preferringMoves(_ pool: [Candidate], for child: String, on date: Date) -> [Candidate] {
        guard let moves = specialCases(child, on: date)?.moves, !moves.isEmpty else { return pool }
        let up = Set(moves.filter(\.up).compactMap(\.subject))
        let first = pool.filter { up.contains($0.subject) }
        if !first.isEmpty { return first }
        let down = Set(moves.filter { !$0.up }.compactMap(\.subject))
        let rest = pool.filter { !down.contains($0.subject) }
        return rest.isEmpty ? pool : rest
    }

    /// Whether a move up names the option's subject: it isn't held back
    /// for a classmate.
    func isMovedUp(_ child: String, subject: UpNextSubject, on date: Date) -> Bool {
        specialCases(child, on: date)?.moves.contains { $0.up && $0.subject == subject } ?? false
    }

    // MARK: Why

    /// The special case that changed this pick, with its words for the Why
    /// line: a move that changed who leads or which lesson she has, or an
    /// only in that placed the lesson on the day. Nil when none did (always,
    /// with no special cases that day).
    func specialCaseNote(
        lead: String, choice: Candidate, options: [String: [Candidate]], size: (Candidate) -> Int, on date: Date
    ) -> (id: String, words: String)? {
        guard let cases = input.specialCases[date], !cases.isEmpty else { return nil }
        let name = names[lead] ?? "She"
        let plainLead = options.keys.min { leads($0, before: $1, options: options, on: date, moves: false) }
        if let plainLead, plainLead != lead {
            if let move = moveUp(lead, options: options[lead] ?? [], on: date) {
                return (move.id, "\(name) goes first: move up" + (move.subject.map { " in \($0.title)" } ?? ""))
            }
            if let move = cases[plainLead]?.moves.first(where: { !$0.up && $0.subject == nil }) {
                return (move.id, "\(names[plainLead] ?? "A child") goes last: move down")
            }
        }
        let mine = options[lead] ?? []
        let plain = bestOption(for: lead, from: mine, size: size, on: date, moves: false).best
        if let plain, plain.lessonID != choice.lessonID {
            if let move = cases[lead]?.moves.first(where: { $0.up && $0.subject == choice.subject }) {
                return (move.id, "\(name) has \(choice.subject.title) first: move up in \(choice.subject.title)")
            }
            if let move = cases[lead]?.moves.first(where: { !$0.up && $0.subject == plain.subject }) {
                return (move.id, "\(name) has \(plain.subject.title) last: move down in \(plain.subject.title)")
            }
        }
        if let onlyIn = cases[lead]?.onlyIn[choice.subject] { return (onlyIn.id, onlyIn.words) }
        return nil
    }
}
