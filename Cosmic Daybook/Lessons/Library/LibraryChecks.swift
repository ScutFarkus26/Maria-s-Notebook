//
//  LibraryChecks.swift
//  Cosmic Daybook
//
//  The library check (plan "Library essentials", Step 2): what looks wrong
//  in the lesson library, in plain words, for `data_checks` and Settings ›
//  Sync and backup › Library check. Read-only: nothing here changes a lesson.
//
//  The checking is pure, over `Item` copies of the lessons, so it is tested
//  without a store and cannot write. The lesson list is the caller's;
//  `report(in:)` leaves out the notes for the guide (`isTeacherNote`), and
//  lists apart the ones children's records already point at
//  (+Notes).
//

import CoreData
import Foundation

nonisolated enum LibraryChecks {

    // MARK: - Input

    /// What the checks read of one lesson.
    struct Item: Equatable, Sendable {
        var id: UUID?
        var name: String
        var area: String
        var sequence: String
        /// `orderInSequence`: the lesson's place in its strand.
        var order: Int
        /// The album file it is linked to, and the zero-based page in it.
        var albumID: String?
        var albumPage: Int

        init(
            id: UUID? = nil, name: String, area: String, sequence: String, order: Int = 0,
            albumID: String? = nil, albumPage: Int = 0
        ) {
            self.id = id
            self.name = name
            self.area = area
            self.sequence = sequence
            self.order = order
            self.albumID = albumID
            self.albumPage = albumPage
        }

        init(_ lesson: CDLesson) {
            self.init(
                id: lesson.id, name: lesson.name, area: lesson.area, sequence: lesson.sequence,
                order: Int(lesson.orderInSequence), albumID: lesson.albumLink?.albumID,
                albumPage: Int(lesson.albumPageIndex)
            )
        }

        /// "Area › Sub-area", or just the area for a lesson with no sub-area.
        var place: String {
            let parts = [area.trimmed(), sequence.trimmed()].filter { !$0.isEmpty }
            return parts.isEmpty ? "no area" : parts.joined(separator: " › ")
        }

        var displayName: String {
            let trimmed = name.trimmed()
            return trimmed.isEmpty ? "(no name)" : trimmed
        }

        var strandKey: String { "\(area.foldedKey())|\(sequence.foldedKey())" }

        var line: Line { Line(lessonID: id, text: "\(displayName), \(place)") }
    }

    // MARK: - Output

    /// One lesson or strand in a finding. `lessonID` is nil for a strand.
    struct Line: Equatable, Sendable {
        var lessonID: UUID?
        var text: String
    }

    /// One thing worth a look: a sentence, then the lessons or strands it is about.
    struct Finding: Equatable, Sendable {
        var summary: String
        var lines: [Line]
    }

    enum Kind: String, CaseIterable, Sendable {
        case sameNameInTwoStrands, similarNames, placeholderNames, similarStrandNames, albumOrder, upcomingNoPages
        case notesWithRecords
    }

    /// One check: a short heading, and what it found.
    struct Section: Equatable, Sendable, Identifiable {
        var kind: Kind
        var findings: [Finding]
        var id: String { kind.rawValue }
        var count: Int { findings.count }

        var title: String {
            switch kind {
            case .sameNameInTwoStrands: "Same name in two strands"
            case .similarNames: "Names that are almost the same"
            case .placeholderNames: "Lessons with no real name"
            case .similarStrandNames: "Strands with almost the same name"
            case .albumOrder: "Order differs from the album"
            case .upcomingNoPages: "Coming up with no pages"
            case .notesWithRecords: "Notes for you that already have children's records"
            }
        }

        /// What to say when the check found nothing.
        var allClear: String {
            switch kind {
            case .sameNameInTwoStrands: "No lesson name is in two strands."
            case .similarNames: "No two names in an area are nearly alike."
            case .placeholderNames: "Every lesson has a name."
            case .similarStrandNames: "No two strands in an area have nearly the same name."
            case .albumOrder: "Every lesson with an album page is in album order."
            case .upcomingNoPages: "Every lesson planned for the next 7 school days has pages."
            case .notesWithRecords: "No note for you has a child's record on it."
            }
        }
    }

    struct Report: Equatable, Sendable {
        var sections: [Section]
        var total: Int { sections.reduce(0) { $0 + $1.count } }
        func section(_ kind: Kind) -> Section? { sections.first { $0.kind == kind } }
    }

    // MARK: - Running

    /// All seven checks over `lessons`. `upcomingWithoutPages` are the
    /// lessons planned in the next 7 school days that have no pages, and
    /// `notesWithRecords` the notes for the guide that children's records
    /// point at; the caller finds both (`upcomingLessonsWithoutPages`,
    /// `notesWithRecords(among:in:)`), since they need the store.
    static func run(
        lessons: [Item], upcomingWithoutPages: [Item] = [], notesWithRecords notes: [NoteRecords] = []
    ) -> Report {
        Report(sections: [
            Section(kind: .sameNameInTwoStrands, findings: sameNameInTwoStrands(lessons)),
            Section(kind: .similarNames, findings: similarNames(lessons)),
            Section(kind: .placeholderNames, findings: placeholderNames(lessons)),
            Section(kind: .similarStrandNames, findings: similarStrandNames(lessons)),
            Section(kind: .albumOrder, findings: albumOrder(lessons)),
            Section(kind: .upcomingNoPages, findings: upcomingNoPages(upcomingWithoutPages)),
            Section(kind: .notesWithRecords, findings: notesWithRecords(notes))
        ])
    }

    // MARK: - Names

    /// Lowercase, accents and punctuation gone, spaces collapsed: "Area of a
    /// Circle." and "area  of a circle" are one name.
    static func normalizedName(_ name: String) -> String {
        let letters = name.foldedKey().unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) || scalar == " " ? Character(scalar) : " "
        }
        return String(letters).foldedKey()
    }

    /// The name with its spaces gone too, so "Checker Board" is "Checkerboard".
    static func compactName(_ name: String) -> String {
        normalizedName(name).replacingOccurrences(of: " ", with: "")
    }

    // MARK: - Same name in two strands

    static func sameNameInTwoStrands(_ lessons: [Item]) -> [Finding] {
        let named = lessons.filter { !normalizedName($0.name).isEmpty }
        let groups = Dictionary(grouping: named) { normalizedName($0.name) }
        return groups.keys.sorted().compactMap { key -> Finding? in
            guard let group = groups[key], Set(group.map(\.strandKey)).count > 1 else { return nil }
            let ordered = group.sorted(by: inLibraryOrder)
            let strands = Set(group.map(\.strandKey)).count
            return Finding(
                summary: "\"\(ordered[0].displayName)\" is in \(strands) strands",
                lines: ordered.map(\.line)
            )
        }
    }

    // MARK: - Placeholder names

    /// Names a lesson gets before anyone names it, folded and with any
    /// trailing number dropped ("Lesson 1", "Untitled 3").
    static let placeholderNameList: Set<String> = [
        "", "untitled", "untitled lesson", "unnamed", "unnamed lesson", "unnamed in the album",
        "new lesson", "lesson"
    ]

    static func isPlaceholder(_ name: String) -> Bool {
        var words = normalizedName(name).split(separator: " ").map(String.init)
        if let last = words.last, last.allSatisfy(\.isNumber), words.count > 1 { words.removeLast() }
        return placeholderNameList.contains(words.joined(separator: " "))
    }

    static func placeholderNames(_ lessons: [Item]) -> [Finding] {
        lessons.filter { isPlaceholder($0.name) }.sorted(by: inLibraryOrder).map { item in
            Finding(summary: "\"\(item.displayName)\" in \(item.place)", lines: [item.line])
        }
    }

    // MARK: - Ordering and grouping helpers

    static func inLibraryOrder(_ lhs: Item, _ rhs: Item) -> Bool {
        let lhsKey = (lhs.area.foldedKey(), lhs.sequence.foldedKey(), lhs.order, lhs.name.foldedKey())
        let rhsKey = (rhs.area.foldedKey(), rhs.sequence.foldedKey(), rhs.order, rhs.name.foldedKey())
        if lhsKey != rhsKey { return lhsKey < rhsKey }
        return (lhs.id?.uuidString ?? "") < (rhs.id?.uuidString ?? "")
    }

    static func inStrandOrder(_ lhs: Item, _ rhs: Item) -> Bool {
        if lhs.order != rhs.order { return lhs.order < rhs.order }
        return inLibraryOrder(lhs, rhs)
    }

    /// Union-find over indexes, for gathering pairs into clusters.
    struct Clusters {
        fileprivate var parent: [Int]
        init(count: Int) { parent = Array(0..<count) }

        mutating func root(_ index: Int) -> Int {
            var current = index
            while parent[current] != current {
                parent[current] = parent[parent[current]]
                current = parent[current]
            }
            return current
        }

        mutating func join(_ first: Int, _ second: Int) {
            let firstRoot = root(first)
            let secondRoot = root(second)
            if firstRoot != secondRoot { parent[secondRoot] = firstRoot }
        }

        /// Clusters of two or more, each in index order, by first member.
        mutating func groups() -> [[Int]] {
            var byRoot: [Int: [Int]] = [:]
            for index in parent.indices { byRoot[root(index), default: []].append(index) }
            return byRoot.values.filter { $0.count > 1 }.sorted { $0[0] < $1[0] }
        }
    }
}
