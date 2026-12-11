//
//  UpNextRunningList.swift
//  Cosmic Daybook
//
//  The running list itself (plan "Up next running list"): every lesson Up
//  next has lined up, today's and the days ahead, as one list in priority
//  order. The engine (`UpNextEngine`) says which lessons and groups; Danny's
//  drags and Claude's reorders say the order (`UpNextLedger.listOrder`), and
//  a pin keeps a lesson where it was put. Pure: the page's model hands it the
//  engine's picks and the ledger's marks.
//

import Foundation

/// What identifies one lesson on the list across reloads: the plan on the
/// calendar when there is one, else the lesson and its group. "planID/lesson/
/// childA+childB", upper-cased ("-" for no plan).
nonisolated struct UpNextToken: Sendable, Hashable {
    var planID: String?
    var lessonID: String
    /// Sorted, upper-cased.
    var children: [String]

    init(planID: String?, lessonID: String, children: [String]) {
        self.planID = planID.map { $0.uppercased() }
        self.lessonID = lessonID.uppercased()
        self.children = Set(children.map { $0.uppercased() }).sorted()
    }

    var text: String { "\(planID ?? "-")/\(lessonID)/\(children.joined(separator: "+"))" }

    init?(_ text: String) {
        let parts = text.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, !parts[1].isEmpty else { return nil }
        self.init(
            planID: parts[0] == "-" || parts[0].isEmpty ? nil : parts[0], lessonID: parts[1],
            children: parts[2].split(separator: "+").map(String.init)
        )
    }

    /// The same lesson on the list: the same plan, or the same lesson and group.
    func sameLesson(as other: UpNextToken) -> Bool {
        if let planID, let otherPlan = other.planID, planID == otherPlan { return true }
        return lessonID == other.lessonID && children == other.children
    }

    /// For each token, the index of the item it stands for, or nil. A plan id
    /// matches first; then the lesson with the most children in common, so a
    /// place survives the morning write turning a preview into a plan, a
    /// child taken off, or a group that changed a little. Each item is
    /// matched once.
    static func match(_ tokens: [UpNextToken], to items: [UpNextToken]) -> [Int?] {
        var result = [Int?](repeating: nil, count: tokens.count)
        var used = Set<Int>()
        var planIndex: [String: Int] = [:]
        for (index, item) in items.enumerated() {
            if let plan = item.planID, planIndex[plan] == nil { planIndex[plan] = index }
        }
        for (position, token) in tokens.enumerated() {
            guard let plan = token.planID, let index = planIndex[plan], !used.contains(index) else { continue }
            result[position] = index
            used.insert(index)
        }
        for (position, token) in tokens.enumerated() where result[position] == nil {
            var best: (index: Int, common: Int)?
            for (index, item) in items.enumerated() where !used.contains(index) && item.lessonID == token.lessonID {
                // A token for a plan never takes another plan's item.
                if let plan = token.planID, let other = item.planID, plan != other { continue }
                let common = Set(item.children).intersection(token.children).count
                guard common > 0 || (item.children.isEmpty && token.children.isEmpty) else { continue }
                if best == nil || common > best?.common ?? 0 { best = (index, common) }
            }
            if let best {
                result[position] = best.index
                used.insert(best.index)
            }
        }
        return result
    }
}

nonisolated enum UpNextListOrder {

    /// The list in order, as indexes into `base` (the engine's order: today's
    /// lessons, then each day ahead). The saved order comes first, for the
    /// lessons it still names; a lesson it doesn't name (new this morning)
    /// goes right after the lesson before it in `base`, or first.
    static func arrange(base: [UpNextToken], saved: [UpNextToken]) -> [Int] {
        var result: [Int] = []
        var seen = Set<Int>()
        for index in UpNextToken.match(saved, to: base).compactMap({ $0 }) where seen.insert(index).inserted {
            result.append(index)
        }
        var lastPlaced: Int?
        for index in base.indices {
            if seen.contains(index) {
                lastPlaced = index
                continue
            }
            let position = lastPlaced.flatMap { placed in result.firstIndex(of: placed).map { $0 + 1 } } ?? 0
            result.insert(index, at: position)
            seen.insert(index)
            lastPlaced = index
        }
        return result
    }

    /// `current` reordered so `requested` comes first, in its order, and the
    /// rest keep theirs after it; a pinned lesson keeps its place. Claude's
    /// reorder and the morning's.
    static func reorder(
        _ current: [UpNextToken], requested: [UpNextToken], pins: [UpNextToken]
    ) -> [UpNextToken] {
        let pinnedPlaces = current.indices.filter { index in pins.contains { $0.sameLesson(as: current[index]) } }
        let pinned = Set(pinnedPlaces)
        let movable = current.indices.filter { !pinned.contains($0) }
        let movableTokens = movable.map { current[$0] }
        let wanted = UpNextToken.match(requested, to: movableTokens).compactMap { $0 }
        var order: [Int] = []
        var taken = Set<Int>()
        for index in wanted where taken.insert(index).inserted { order.append(index) }
        order += movableTokens.indices.filter { !taken.contains($0) }
        var result: [UpNextToken] = []
        var next = order.makeIterator()
        for place in current.indices {
            if pinned.contains(place) {
                result.append(current[place])
            } else if let index = next.next() {
                result.append(movableTokens[index])
            }
        }
        return result
    }

    /// `current` with the lesson at `from` moved to `to` (a drag): the lesson
    /// dragged goes where it was dropped; every pinned lesson but it keeps its
    /// place.
    static func move(
        _ current: [UpNextToken], from source: IndexSet, to destination: Int, pins: [UpNextToken]
    ) -> [UpNextToken] {
        // As SwiftUI's `move(fromOffsets:toOffset:)` does it, without SwiftUI.
        let dragged = source.sorted().map { current[$0] }
        let before = current.indices.filter { $0 < destination && !source.contains($0) }.map { current[$0] }
        let after = current.indices.filter { $0 >= destination && !source.contains($0) }.map { current[$0] }
        let moved = before + dragged + after
        let stay = current.indices.filter { index in
            let token = current[index]
            return pins.contains { $0.sameLesson(as: token) } && !dragged.contains { $0.sameLesson(as: token) }
        }
        guard !stay.isEmpty else { return moved }
        var rest = moved.filter { token in !stay.contains { current[$0].sameLesson(as: token) } }
        for place in stay.sorted() {
            rest.insert(current[place], at: min(place, rest.count))
        }
        return rest
    }
}
