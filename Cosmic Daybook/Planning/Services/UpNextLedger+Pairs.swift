//
//  UpNextLedger+Pairs.swift
//  Cosmic Daybook
//
//  Keep together / keep apart (pass 2, 2026-12-11): Danny's named pairs,
//  read when Up next forms groups, set in Settings › Up next and over MCP
//  (`keep_together`). And his manual swaps: the children he adds to or takes
//  off a group Up next wrote, noted day by day. Both are Up next marks
//  (`CDUpNextMark`), so no schema change.
//

import Foundation

/// Two children Danny wants in the same group, or never in one.
nonisolated struct UpNextPair: Sendable, Hashable, Identifiable {
    enum Kind: String, Sendable, Hashable, CaseIterable {
        case together, apart

        var title: String { self == .together ? "Keep together" : "Keep apart" }
    }

    let kind: Kind
    /// Sorted, so a pair has one spelling.
    let first: String
    let second: String

    init(_ kind: Kind, _ one: String, _ other: String) {
        self.kind = kind
        (first, second) = one < other ? (one, other) : (other, one)
    }

    var id: String { "\(kind.rawValue)|\(first)|\(second)" }
    var key: String { "\(first)|\(second)" }

    init?(entry: String) {
        let parts = entry.split(separator: "|").map(String.init)
        guard parts.count == 3, let kind = Kind(rawValue: parts[0]), parts[1] != parts[2] else { return nil }
        self.init(kind, parts[1], parts[2])
    }
}

/// One child Danny added to, or took off, a group Up next wrote.
nonisolated struct UpNextSwap: Sendable, Hashable {
    let day: Date
    let planID: String
    let childID: String
    let added: Bool
}

extension UpNextLedger {

    nonisolated static let pairsKey = keyPrefix + "pairs"
    nonisolated static let wroteGroupsKey = keyPrefix + "wroteGroups"
    nonisolated static let swapsKey = keyPrefix + "swaps"
    /// Swaps and written groups older than this are let go.
    nonisolated static let swapsKeptDays = 60

    // MARK: Pairs

    var pairs: [UpNextPair] { read(Self.pairsKey).compactMap(UpNextPair.init(entry:)) }

    /// Sets a pair; a pair is either together or apart, never both.
    func setPair(_ pair: UpNextPair, on: Bool) {
        let entries = read(Self.pairsKey)
        var kept = entries.filter { UpNextPair(entry: $0)?.key != pair.key }
        if on { kept.append(pair.id) }
        if kept != entries { write(Self.pairsKey, kept.isEmpty ? nil : kept.sorted()) }
    }

    // MARK: Swaps

    /// Notes the groups the morning write made: "day|plan|a+b".
    func recordWrittenGroups(_ groups: [String: [String]], on day: Date) {
        let stamp = Self.dayString(day)
        let entries = read(Self.wroteGroupsKey)
        var kept = entries.filter { Self.isRecent($0, before: day) }
        for (planID, children) in groups {
            let entry = "\(stamp)|\(planID.uppercased())|\(children.map { $0.uppercased() }.sorted().joined(separator: "+"))"
            if !kept.contains(where: { $0.hasPrefix("\(stamp)|\(planID.uppercased())|") }) { kept.append(entry) }
        }
        if kept != entries { write(Self.wroteGroupsKey, kept.isEmpty ? nil : kept) }
    }

    /// The groups written on `day`: plan → children (upper-cased).
    func writtenGroups(on day: Date) -> [String: Set<String>] {
        let stamp = Self.dayString(day) + "|"
        var groups: [String: Set<String>] = [:]
        for entry in read(Self.wroteGroupsKey) where entry.hasPrefix(stamp) {
            let parts = entry.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 3 else { continue }
            groups[parts[1]] = Set(parts[2].split(separator: "+").map(String.init))
        }
        return groups
    }

    /// Notes how today's written groups differ from what they hold now,
    /// leaving out `ignoring` (taken off as absent, not ready or not today).
    /// Returns the swaps it noted for the first time.
    @discardableResult
    func recordSwaps(now plans: [String: Set<String>], ignoring: Set<String>, on day: Date) -> [UpNextSwap] {
        let written = writtenGroups(on: day)
        guard !written.isEmpty else { return [] }
        let stamp = Self.dayString(day)
        let entries = read(Self.swapsKey)
        var kept = entries.filter { Self.isRecent($0, before: day) }
        var noted: [UpNextSwap] = []
        let ignored = Set(ignoring.map { $0.uppercased() })
        for (planID, wrote) in written {
            guard let current = plans[planID] ?? plans.first(where: { $0.key.uppercased() == planID })?.value
            else { continue }
            let now = Set(current.map { $0.uppercased() })
            let changes = now.subtracting(wrote).map { ($0, true) }
                + wrote.subtracting(now).subtracting(ignored).map { ($0, false) }
            for (child, added) in changes {
                let entry = "\(stamp)|\(planID)|\(added ? "+" : "-")\(child)"
                guard !kept.contains(entry) else { continue }
                kept.append(entry)
                noted.append(UpNextSwap(day: day, planID: planID, childID: child, added: added))
            }
        }
        if kept != entries { write(Self.swapsKey, kept.isEmpty ? nil : kept) }
        return noted
    }

    /// Every swap noted, oldest first.
    var swaps: [UpNextSwap] {
        read(Self.swapsKey).compactMap { entry in
            let parts = entry.split(separator: "|").map(String.init)
            guard parts.count == 3, let day = Self.day(from: parts[0]), let sign = parts[2].first else { return nil }
            return UpNextSwap(day: day, planID: parts[1], childID: String(parts[2].dropFirst()), added: sign == "+")
        }
    }

    private static func isRecent(_ entry: String, before day: Date) -> Bool {
        guard let stamp = entry.split(separator: "|").first, let date = Self.day(from: String(stamp)) else {
            return false
        }
        return day.timeIntervalSince(date) < Double(swapsKeptDays) * 86_400
    }
}
