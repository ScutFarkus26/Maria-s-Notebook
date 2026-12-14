//
//  UpNextException+Clashes.swift
//  Cosmic Daybook
//
//  Two special cases that clash, and the "Still need these?" check-in (plan
//  "Up next in three layers", steps 4 and 5). Two clash when they pull the
//  same child the opposite way: move up and move down (same subject, or
//  either with none), only in and not on (same subject), or keep with and
//  keep apart (the same two children). The newer wins; the page says so.
//

import Foundation

nonisolated extension UpNextException {

    /// What a clash is keyed by, or nil for a kind that never clashes.
    private var clashGroup: String? {
        let child = children.first?.uppercased() ?? ""
        switch kind {
        case .moveUp, .moveDown: return "move|\(child)"
        case .onlyIn, .notOn: return "days|\(child)|\(subject?.rawValue ?? "*")"
        case .keepWith, .keepApart: return "pair|" + children.map { $0.uppercased() }.sorted().joined(separator: ",")
        default: return nil
        }
    }

    /// Whether `self` and `other` pull the same child the opposite way.
    func clashes(with other: UpNextException) -> Bool {
        guard id != other.id, kind != other.kind, let group = clashGroup, group == other.clashGroup
        else { return false }
        if kind == .moveUp || kind == .moveDown {
            // Move up in Math and move down in Language don't clash.
            guard let one = subject, let two = other.subject else { return true }
            return one == two
        }
        return true
    }

    /// Of `exceptions` (in saved order, oldest first), each one a newer one
    /// clashes with: loser id → winner id. The newer is the later `addedAt`;
    /// with none, the later saved.
    static func overruled(_ exceptions: [UpNextException]) -> [String: String] {
        var result: [String: String] = [:]
        for (index, one) in exceptions.enumerated() {
            for (otherIndex, other) in exceptions.enumerated() where one.clashes(with: other) {
                let oneTime = one.addedAt ?? .distantPast
                let otherTime = other.addedAt ?? .distantPast
                let otherIsNewer = otherTime != oneTime ? otherTime > oneTime : otherIndex > index
                if otherIsNewer { result[one.id] = other.id }
            }
        }
        return result
    }

    /// The ones that hold on `day` and aren't overruled by a newer one that also holds.
    static func inForce(_ exceptions: [UpNextException], on day: Date, calendar: Calendar) -> [UpNextException] {
        let holding = exceptions.filter { $0.holds(on: day, calendar: calendar) }
        let losers = overruled(holding)
        return holding.filter { losers[$0.id] == nil }
    }

    // MARK: Still need these?

    /// Ongoing with nothing to end it: no date, no end of its own.
    var staysUntilTurnedOff: Bool { span == .everyWeek && endsWhen == nil && endedOn == nil }

    /// Whether "Still need these?" asks about it on `today`: it stays until
    /// turned off and `weeks` weeks have passed since it was last kept or
    /// added. One with neither date is never asked (the daily pass gives it a
    /// `keptOn` the first time it is read). `weeks` 0 turns the check-in off.
    func needsCheckIn(today: Date, weeks: Int, calendar: Calendar) -> Bool {
        guard weeks > 0, staysUntilTurnedOff else { return false }
        let since = keptOn.flatMap { UpNextLedger.day(from: $0, calendar: calendar) }
            ?? addedAt.map { calendar.startOfDay(for: $0) }
        guard let since, let due = calendar.date(byAdding: .day, value: weeks * 7, to: since) else { return false }
        return calendar.startOfDay(for: today) >= due
    }
}
