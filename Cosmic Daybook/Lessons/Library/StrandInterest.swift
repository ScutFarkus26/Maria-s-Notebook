// StrandInterest.swift
// Cultural strands children ask for (plan "Library essentials", Step 6;
// mockup board 4): for Biology, Geography and History, each album's key
// stories as whole-class openers, then each strand as a card with who asked
// for it, who it is open to, and the next lesson for the group.
//
// Nothing here is new data. An ask is the existing Mark ready: an Inbox plan
// (a plan with no day, not given) naming the child (`UpNextReadyWriter`,
// MCP `mark_ready`). A key story is a story-format lesson that is no other
// story's child (`lessonFormat == .story`, no `parentStoryID`): the clearest
// signal the library already has. `isKeyLesson` was passed over because the
// Class Grid also counts every strand's first lesson as one. A story opens a
// strand when it is filed in it, or a lesson in it names the story as its
// parent story or a prerequisite; a strand no story opens is open to the
// whole class.
//
// Steps that share one file are one presentation: consecutive lessons whose
// pages (`LessonPlanDocument.attachment(for:)`) are the same file record or
// carry the same file name count as one step, for display only. The records
// stay per lesson.
//
// Pure: value types in, value types out. `LibraryModel+Interest` reads the
// notebook into an `Input`.

import Foundation

nonisolated enum StrandInterest {

    /// The albums the screen is for.
    static let areas = ["Biology", "Geography", "History"]

    /// Whether `area` is one of them (trimmed, any case).
    static func isCultural(_ area: String) -> Bool {
        areas.contains { $0.caseInsensitiveCompare(area.trimmed()) == .orderedSame }
    }

    // MARK: - Input

    /// A lesson's pages, enough to tell whether two lessons share one file.
    struct Pages: Hashable, Sendable {
        let attachmentID: String
        let fileName: String

        func isSameFile(as other: Pages) -> Bool {
            attachmentID == other.attachmentID
                || (!fileName.isEmpty && fileName.caseInsensitiveCompare(other.fileName) == .orderedSame)
        }
    }

    /// One lesson that can be given (notes for you and merged-away lessons
    /// are never read in).
    struct Lesson: Hashable, Sendable {
        /// `uuidString`.
        let id: String
        let name: String
        let isStory: Bool
        /// The story it belongs to, `uuidString`.
        var parentStoryID: String?
        var prerequisiteIDs: [String] = []
        var pages: Pages?

        /// A story that is no other story's child.
        var isKeyStory: Bool { isStory && (parentStoryID ?? "").isEmpty }
    }

    /// One strand: its name ("" for lessons filed under none) and its
    /// lessons in taught order.
    struct Strand: Hashable, Sendable {
        let name: String
        let lessons: [Lesson]
    }

    struct Input: Sendable {
        var area: String
        /// In the album's taught order.
        var strands: [Strand]
        /// The children counted: id (`uuidString`) → short name.
        var roster: [String: String]
        /// lesson id → the children on record as having had it.
        var had: [String: Set<String>] = [:]
        /// lesson id → the children an Inbox plan of it names (their ask).
        var asked: [String: Set<String>] = [:]
    }

    // MARK: - Output

    struct Child: Hashable, Identifiable, Sendable {
        let id: String
        let name: String
    }

    struct LessonRef: Hashable, Sendable {
        let id: String
        let name: String
    }

    /// A child's ask for a later lesson than the group's.
    struct LaterAsk: Hashable, Sendable {
        let child: Child
        let lesson: LessonRef
    }

    /// A whole-class opener.
    struct KeyStory: Hashable, Identifiable, Sendable {
        let lesson: LessonRef
        let givenCount: Int
        let classSize: Int
        /// The strands it opens, by name, in the album's order.
        let opens: [String]
        var id: String { lesson.id }

        /// "Given to 7 of 18 · opens Botany, Zoology".
        var line: String {
            var parts = [givenCount == 0 ? "Not yet given" : "Given to \(givenCount) of \(classSize)"]
            if !opens.isEmpty { parts.append("opens " + opens.map(strandTitle).joined(separator: ", ")) }
            return parts.joined(separator: " · ")
        }
    }

    /// One strand's card.
    struct Card: Hashable, Identifiable, Sendable {
        let strand: String
        let lessonCount: Int
        /// Lessons that share one file counted once.
        let stepCount: Int
        /// Every child with an ask in the strand, by name.
        let askers: [Child]
        /// Children who have heard every key story that opens the strand;
        /// the whole class when none does.
        let openTo: Int
        let hasKeyStory: Bool
        /// The earliest lesson in taught order anyone asked for.
        let groupLesson: LessonRef?
        /// The children who asked for it.
        let group: [Child]
        /// Those of them who haven't heard the strand's key story.
        let notHeard: [Child]
        /// Asks for later lessons in the strand.
        let laterAsks: [LaterAsk]
        /// The first lesson someone in the class hasn't had: where a strand
        /// with no asks starts.
        let firstLesson: LessonRef?
        var id: String { strand }

        var title: String { strandTitle(strand) }

        /// "7 lessons", or "51 lessons → about 10 steps".
        var countLine: String { StrandInterest.countLine(lessons: lessonCount, steps: stepCount) }

        /// The line under Asked.
        var statusLine: String {
            let open = "Open to \(openTo)"
            if !notHeard.isEmpty {
                let count = notHeard.count
                return "\(open) · \(count) \(count == 1 ? "hasn't" : "haven't") heard the story: offer it first"
            }
            switch group.count {
            case 0:
                if let firstLesson { return "\(open) · \(firstLesson.name) first" }
                return "\(open) · everyone has had every lesson"
            case 1: return "\(open) · one more ask makes a group"
            default: return "\(open) · next lesson for the group: \(groupLesson?.name ?? "")"
            }
        }

        /// "Also asked: Shira for The Root Hairs".
        var laterLine: String? {
            guard !laterAsks.isEmpty else { return nil }
            return "Also asked: " + laterAsks.map { "\($0.child.name) for \($0.lesson.name)" }.joined(separator: ", ")
        }

        /// "Plan group of 3", "Plan for Yoni", or nil with no asks.
        var planTitle: String? {
            switch group.count {
            case 0: nil
            case 1: "Plan for \(group[0].name)"
            default: "Plan group of \(group.count)"
            }
        }

        /// The lesson Add a child marks ready.
        var addTarget: LessonRef? { groupLesson ?? firstLesson }
    }

    struct Board: Hashable, Sendable {
        let area: String
        let keyStories: [KeyStory]
        let cards: [Card]
    }

    // MARK: - Building

    static func board(_ input: Input) -> Board {
        let classSize = input.roster.count
        let stories = input.strands.flatMap(\.lessons).filter(\.isKeyStory)
        let storyIDs = Set(stories.map { $0.id.uppercased() })

        // story id → the strands it opens.
        var opens: [String: [String]] = [:]
        var openers: [String: Set<String>] = [:]
        for strand in input.strands {
            var linked = Set<String>()
            for lesson in strand.lessons {
                if lesson.isKeyStory { linked.insert(lesson.id.uppercased()) }
                if let parent = lesson.parentStoryID?.uppercased(), storyIDs.contains(parent) { linked.insert(parent) }
                for prerequisite in lesson.prerequisiteIDs where storyIDs.contains(prerequisite.uppercased()) {
                    linked.insert(prerequisite.uppercased())
                }
            }
            openers[strand.name] = linked
            for story in linked where strand.lessons.contains(where: { !$0.isKeyStory }) {
                opens[story, default: []].append(strand.name)
            }
        }

        let keyStories = stories.map { story in
            KeyStory(
                lesson: LessonRef(id: story.id, name: story.name),
                givenCount: (input.had[story.id] ?? []).intersection(input.roster.keys).count,
                classSize: classSize,
                opens: opens[story.id.uppercased()] ?? []
            )
        }
        let cards = input.strands.compactMap { strand -> Card? in
            let lessons = strand.lessons.filter { !$0.isKeyStory }
            guard !lessons.isEmpty else { return nil }
            return card(for: strand.name, lessons: lessons, openers: openers[strand.name] ?? [], input: input)
        }
        return Board(area: input.area, keyStories: keyStories, cards: cards)
    }

    private static func card(for name: String, lessons: [Lesson], openers: Set<String>, input: Input) -> Card {
        func child(_ id: String) -> Child? { input.roster[id].map { Child(id: id, name: $0) } }
        func children(_ ids: Set<String>) -> [Child] {
            ids.compactMap(child).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        let roster = Set(input.roster.keys)
        // Open to: those who have had every story that opens the strand.
        let storyIDs = input.strands.flatMap(\.lessons).filter { openers.contains($0.id.uppercased()) }.map(\.id)
        let open = storyIDs.reduce(roster) { $0.intersection(input.had[$1] ?? []) }

        let asks = lessons.map { lesson in (lesson, (input.asked[lesson.id] ?? []).intersection(roster)) }
        let first = asks.first { !$0.1.isEmpty }
        let groupIDs = first?.1 ?? []
        var later: [LaterAsk] = []
        var seen = groupIDs
        for (lesson, askers) in asks where lesson.id != first?.0.id {
            for asker in children(askers.subtracting(seen)) {
                later.append(LaterAsk(child: asker, lesson: LessonRef(id: lesson.id, name: lesson.name)))
            }
            seen.formUnion(askers)
        }
        let startLesson = lessons.first { !roster.isSubset(of: input.had[$0.id] ?? []) }
        return Card(
            strand: name,
            lessonCount: lessons.count,
            stepCount: steps(lessons).count,
            askers: children(asks.reduce(into: Set<String>()) { $0.formUnion($1.1) }),
            openTo: open.count,
            hasKeyStory: !storyIDs.isEmpty,
            groupLesson: first.map { LessonRef(id: $0.0.id, name: $0.0.name) },
            group: children(groupIDs),
            notHeard: storyIDs.isEmpty ? [] : children(groupIDs.subtracting(open)),
            laterAsks: later,
            firstLesson: startLesson.map { LessonRef(id: $0.id, name: $0.name) }
        )
    }

    // MARK: - Steps

    /// `lessons` (one strand, in order) as steps: a run of lessons whose
    /// pages are one file is one step; a lesson with no pages is its own.
    static func steps(_ lessons: [Lesson]) -> [[Lesson]] {
        var result: [[Lesson]] = []
        for lesson in lessons {
            if let pages = lesson.pages, let lastPages = result.last?.first?.pages,
               pages.isSameFile(as: lastPages) {
                result[result.count - 1].append(lesson)
            } else {
                result.append([lesson])
            }
        }
        return result
    }

    /// "7 lessons", or "51 lessons → about 10 steps" when steps share files.
    static func countLine(lessons: Int, steps: Int) -> String {
        let lessonsText = lessons == 1 ? "1 lesson" : "\(lessons) lessons"
        guard steps < lessons else { return lessonsText }
        return "\(lessonsText) → about \(steps) \(steps == 1 ? "step" : "steps")"
    }

    /// A strand's name on screen: "Other" for lessons filed under none.
    static func strandTitle(_ name: String) -> String {
        name.trimmed().isEmpty ? "Other" : name
    }
}
