//
//  UpNextException+Clashes.swift
//  Cosmic Daybook
//
//  Two special cases that clash, and the "Still need these?" check-in (plan
//  "Up next in three layers", steps 4 and 5). Two clash when they pull the
//  same child the opposite way: move up and move down (same subject, or
//  either with none), only in and not on or two only ins (same subject), or
//  keep with and keep apart (the same two children). A clash is settled
//  child by child, so an only in for several children loses only for the
//  child a newer case names. The newer wins, and only while it is in force
//  itself: one a still newer case overrules overrules nothing. The page
//  says which.
//

import Foundation

nonisolated extension UpNextException {

    /// The pair, as a clash is keyed for keep with and keep apart.
    private var pairKey: String { "pair|" + children.map { $0.uppercased() }.sorted().joined(separator: ",") }

    /// What a clash over `child` is keyed by, or nil for a kind that never clashes.
    private func clashKey(child: String) -> String? {
        switch kind {
        case .moveUp, .moveDown: "move|\(child.uppercased())"
        case .onlyIn, .notOn: "days|\(child.uppercased())|\(subject?.rawValue ?? "*")"
        case .keepWith, .keepApart: pairKey
        case .unavailable, .twoInHalf, .pauseSubject, .atMostPerWeek: nil
        }
    }

    /// Every key it can clash on: one for each of its children, or the pair's.
    private var clashKeys: [String] {
        if kind.isPair { return [pairKey] }
        var seen = Set<String>()
        return children.compactMap { clashKey(child: $0) }.filter { seen.insert($0).inserted }
    }

    /// Whether the two pull opposite ways once they share a key.
    private func pullsAgainst(_ other: UpNextException) -> Bool {
        guard id != other.id else { return false }
        switch (kind, other.kind) {
        case (.moveUp, .moveDown), (.moveDown, .moveUp):
            // Move up in Math and move down in Language don't clash.
            guard let one = subject, let two = other.subject else { return true }
            return one == two
        case (.onlyIn, .notOn), (.notOn, .onlyIn), (.onlyIn, .onlyIn),
             (.keepWith, .keepApart), (.keepApart, .keepWith):
            // The key carries the subject (or the pair), so it is the same one.
            return true
        default:
            return false
        }
    }

    /// Whether `self` and `other` pull the same child the opposite way.
    func clashes(with other: UpNextException) -> Bool {
        pullsAgainst(other) && !Set(clashKeys).isDisjoint(with: other.clashKeys)
    }

    /// Whether `one`, saved at `oneIndex`, is newer than `other`: the later
    /// `addedAt`; with none, or the same, the later saved.
    private static func isNewer(
        _ one: UpNextException, at oneIndex: Int, than other: UpNextException, at otherIndex: Int
    ) -> Bool {
        let (oneTime, otherTime) = (one.addedAt ?? .distantPast, other.addedAt ?? .distantPast)
        return oneTime != otherTime ? oneTime > otherTime : oneIndex > otherIndex
    }

    /// Each case that loses a clash, by its place in `exceptions`: the keys
    /// it loses on, each with the place of the case that beats it there.
    /// Settled newest first, and a case beats others only on the keys where
    /// nothing newer has beaten it.
    private static func losses(_ exceptions: [UpNextException]) -> [Int: [String: Int]] {
        let newestFirst = exceptions.indices.sorted {
            isNewer(exceptions[$0], at: $0, than: exceptions[$1], at: $1)
        }
        var standing: [String: [Int]] = [:]
        var lost: [Int: [String: Int]] = [:]
        for index in newestFirst {
            let exception = exceptions[index]
            for key in exception.clashKeys {
                if let winner = standing[key]?.first(where: { exceptions[$0].pullsAgainst(exception) }) {
                    lost[index, default: [:]][key] = winner
                } else {
                    standing[key, default: []].append(index)
                }
            }
        }
        return lost
    }

    /// Of `exceptions` (in saved order, oldest first), each one a newer one
    /// in force overrules, for at least one of its children: loser id →
    /// winner id. The newer is the later `addedAt`; with none, the later saved.
    static func overruled(_ exceptions: [UpNextException]) -> [String: String] {
        var result: [String: String] = [:]
        let lost = losses(exceptions)
        for index in lost.keys.sorted() {
            guard let keys = lost[index], let key = keys.keys.min(), let winner = keys[key] else { continue }
            result[exceptions[index].id] = exceptions[winner].id
        }
        return result
    }

    /// The ones that hold on `day`, each kept to the children nothing newer
    /// that holds that day overrules it for (a pair, both or neither); one
    /// overruled for every child is left out.
    static func inForce(_ exceptions: [UpNextException], on day: Date, calendar: Calendar) -> [UpNextException] {
        let holding = exceptions.filter { $0.holds(on: day, calendar: calendar) }
        let lost = losses(holding)
        return holding.indices.compactMap { index -> UpNextException? in
            let exception = holding[index]
            guard let keys = lost[index] else { return exception }
            guard !exception.kind.isPair else { return nil }
            var kept = exception
            kept.children = exception.children.filter { child in
                exception.clashKey(child: child).map { keys[$0] == nil } ?? true
            }
            return kept.children.isEmpty ? nil : kept
        }
    }

    // MARK: Still need these?

    /// Where the check-in's clock starts for an entry with neither `keptOn`
    /// nor `addedAt`: one saved before this build, or saved again by an
    /// older build (which drops both). The day this build's check-in began:
    /// the same on every device, so nothing is written to start it.
    static let clockStartWithoutDates = "2026-12-14"

    /// Ongoing with no date to end it: every week, not turned off. One with
    /// an end of its own counts too, since the app may never see that end met.
    var staysUntilTurnedOff: Bool { span == .everyWeek && endedOn == nil }

    /// Whether "Still need these?" asks about it on `today`: it stays until
    /// turned off and `weeks` weeks have passed since it was last kept or
    /// added (`clockStartWithoutDates` with neither). `weeks` 0 turns the
    /// check-in off.
    func needsCheckIn(today: Date, weeks: Int, calendar: Calendar) -> Bool {
        guard weeks > 0, staysUntilTurnedOff else { return false }
        let since = keptOn.flatMap { UpNextLedger.day(from: $0, calendar: calendar) }
            ?? addedAt.map { calendar.startOfDay(for: $0) }
            ?? UpNextLedger.day(from: Self.clockStartWithoutDates, calendar: calendar)
        guard let since, let due = calendar.date(byAdding: .day, value: weeks * 7, to: since) else { return false }
        return calendar.startOfDay(for: today) >= due
    }
}
