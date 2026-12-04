//
//  LibraryChecks+Similar.swift
//  Cosmic Daybook
//
//  Library check: names and strand names that are nearly the same.
//

import CoreData
import Foundation

nonisolated extension LibraryChecks {

    // MARK: - Near-duplicate names

    /// Names in one area that are the same words spaced differently, or one
    /// or two letters apart. Kept conservative: short names must match
    /// exactly once spaces are gone, a difference in a number or a trailing
    /// letter ("Part A", "Part B", "Lesson 2") never counts, and two
    /// letters only for long names.
    static func similarNames(_ lessons: [Item]) -> [Finding] {
        var findings: [Finding] = []
        let byArea = Dictionary(grouping: lessons) { $0.area.foldedKey() }
        for areaKey in byArea.keys.sorted() {
            guard let inArea = byArea[areaKey] else { continue }
            let candidates = inArea.filter { !normalizedName($0.name).isEmpty }
            var cluster = Clusters(count: candidates.count)
            for first in 0..<candidates.count {
                for second in (first + 1)..<max(first + 1, candidates.count)
                where areSimilar(candidates[first].name, candidates[second].name) {
                    cluster.join(first, second)
                }
            }
            for members in cluster.groups() {
                let items = members.map { candidates[$0] }.sorted(by: inLibraryOrder)
                let area = items[0].area.trimmed()
                findings.append(Finding(
                    summary: "Nearly the same name in \(area.isEmpty ? "no area" : area)",
                    lines: items.map(\.line)
                ))
            }
        }
        return findings
    }

    static func areSimilar(_ lhs: String, _ rhs: String) -> Bool {
        let left = normalizedName(lhs)
        let right = normalizedName(rhs)
        guard left != right else { return false }
        let leftCompact = left.replacingOccurrences(of: " ", with: "")
        let rightCompact = right.replacingOccurrences(of: " ", with: "")
        if leftCompact == rightCompact { return true }
        return closeByLetters(leftCompact, rightCompact, words: (left, right))
    }

    /// One letter apart from 8 letters up, two from 14; never when the
    /// difference is a digit or a short last word ("A", "II", "3").
    private static func closeByLetters(_ left: String, _ right: String, words: (String, String)) -> Bool {
        let shorter = min(left.count, right.count)
        let allowed = shorter >= 14 ? 2 : (shorter >= 8 ? 1 : 0)
        guard allowed > 0, abs(left.count - right.count) <= allowed else { return false }
        guard !endsInDifferentShortWord(words.0, words.1), left != right + "s", right != left + "s" else {
            return false
        }
        let leftChars = Array(left)
        let rightChars = Array(right)
        guard let distance = boundedDistance(leftChars, rightChars, limit: allowed), distance > 0 else {
            return false
        }
        return !differenceIsADigit(leftChars, rightChars)
    }

    private static func endsInDifferentShortWord(_ left: String, _ right: String) -> Bool {
        guard let leftLast = left.split(separator: " ").last, let rightLast = right.split(separator: " ").last,
              leftLast != rightLast else { return false }
        return leftLast.count <= 3 || rightLast.count <= 3
    }

    /// Whether every character that differs, at either end of the shared
    /// stretch, is a digit.
    private static func differenceIsADigit(_ left: [Character], _ right: [Character]) -> Bool {
        var prefix = 0
        while prefix < min(left.count, right.count), left[prefix] == right[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < min(left.count, right.count) - prefix,
              left[left.count - 1 - suffix] == right[right.count - 1 - suffix] { suffix += 1 }
        let differing = left[prefix..<(left.count - suffix)] + right[prefix..<(right.count - suffix)]
        return differing.contains { $0.isNumber }
    }

    /// Edit distance (insert, delete, change), or nil when it passes `limit`.
    static func boundedDistance(_ left: [Character], _ right: [Character], limit: Int) -> Int? {
        if abs(left.count - right.count) > limit { return nil }
        var previous = Array(0...right.count)
        for leftIndex in 1...max(1, left.count) where leftIndex <= left.count {
            var current = [leftIndex] + Array(repeating: 0, count: right.count)
            for rightIndex in 1...max(1, right.count) where rightIndex <= right.count {
                let cost = left[leftIndex - 1] == right[rightIndex - 1] ? 0 : 1
                current[rightIndex] = min(
                    previous[rightIndex] + 1, current[rightIndex - 1] + 1, previous[rightIndex - 1] + cost
                )
            }
            if (current.min() ?? 0) > limit { return nil }
            previous = current
        }
        let distance = previous[right.count]
        return distance <= limit ? distance : nil
    }


    // MARK: - Strand names

    static func similarStrandNames(_ lessons: [Item]) -> [Finding] {
        var findings: [Finding] = []
        let byArea = Dictionary(grouping: lessons) { $0.area.foldedKey() }
        for areaKey in byArea.keys.sorted() {
            guard let inArea = byArea[areaKey] else { continue }
            // One entry per distinct spelling, so "Measurment" and "measurment" count as two.
            let spellings = Dictionary(grouping: inArea.filter { !$0.sequence.trimmed().isEmpty }) {
                $0.sequence.trimmed()
            }
            let names = spellings.keys.sorted()
            var cluster = Clusters(count: names.count)
            for first in 0..<names.count {
                for second in (first + 1)..<max(first + 1, names.count)
                where areSimilarStrands(names[first], names[second]) {
                    cluster.join(first, second)
                }
            }
            for members in cluster.groups() {
                let area = inArea[0].area.trimmed()
                let lines = members.map { names[$0] }.map { name -> Line in
                    let count = spellings[name]?.count ?? 0
                    return Line(lessonID: nil, text: "\(name) (\(count) \(count == 1 ? "lesson" : "lessons"))")
                }
                findings.append(Finding(
                    summary: "Strands that may be one, in \(area.isEmpty ? "no area" : area)", lines: lines
                ))
            }
        }
        return findings
    }

    /// Same letters apart from case and spacing, or one letter apart from 6 letters up.
    static func areSimilarStrands(_ lhs: String, _ rhs: String) -> Bool {
        let left = compactName(lhs)
        let right = compactName(rhs)
        if left == right { return true }
        let shorter = min(left.count, right.count)
        guard shorter >= 6, !endsInDifferentShortWord(normalizedName(lhs), normalizedName(rhs)) else { return false }
        let leftChars = Array(left)
        let rightChars = Array(right)
        guard boundedDistance(leftChars, rightChars, limit: 1) != nil else { return false }
        return !differenceIsADigit(leftChars, rightChars)
    }
}
