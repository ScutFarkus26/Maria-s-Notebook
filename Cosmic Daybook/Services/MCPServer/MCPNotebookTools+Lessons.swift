//
//  MCPNotebookTools+Lessons.swift
//  Cosmic Daybook
//
//  Naming a lesson from the curriculum: the search tool a model calls
//  before recording a presentation, and the resolver that turns whatever
//  the guide called the lesson into one CDLesson — refusing to guess when
//  the name matches more than one.
//

import CoreData
import Foundation

extension MCPNotebookTools {

    // MARK: - Find Lessons

    static func findLessonsTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "find_lessons",
            title: "Find Lessons",
            description: "Look up lessons in the guide's curriculum by name, area, or sequence. "
                + "Call this before record_presentation to get the exact lesson, and to check "
                + "which of several similar lessons the guide means. Each result is "
                + "[lesson id=<uuid>] — pass the id or the exact name to record_presentation. A lesson "
                + "with files of its own has \" · files: <titles>\"; one that needs other lessons first ends "
                + "with \" · needs: <names>\". "
                + "One marked \"(note for you)\" is a note to read, never given or recorded. Pass query to search "
                + "(at most 25 results), or area (and optionally sub_area) to list a whole area in taught order "
                + "with no cap.",
            inputSchema: [
                "type": "object",
                "properties": .object([
                    "query": [
                        "type": "string",
                        "description": .string("Part of a lesson name, area, or sequence — "
                            + "e.g. \"racks and tubes\", \"golden beads\", \"geometry\". "
                            + "Required unless area is given.")
                    ],
                    "limit": [
                        "type": "integer",
                        "description": "With query: maximum lessons to return, 1-25 (default 10)"
                    ]
                ].merging(lessonsByAreaSchema) { current, _ in current })
            ],
            annotations: .readOnly,
            handler: { arguments in
                if nonEmpty(arguments["area"]?.stringValue) != nil {
                    return try listLessonsByArea(arguments: arguments, in: context())
                }
                guard let query = arguments["query"]?.stringValue?.trimmed(), !query.isEmpty else {
                    throw MCPToolError("Pass query to search for lessons, or area to list an area.")
                }
                let limit = intArgument(arguments, "limit", default: 10, range: 1...25)
                return findLessons(matching: query, limit: limit, in: context())
            }
        )
    }

    private static func findLessons(
        matching query: String, limit: Int, in modelContext: NSManagedObjectContext
    ) -> String {
        let token = query.folded()
        guard !token.isEmpty else { return "A search term is required." }

        let matches = modelContext.safeFetch(CDFetchRequest(CDLesson.self))
            .compactMap { lesson -> (lesson: CDLesson, rank: Int)? in
                guard !lesson.isRetired, let rank = matchRank(of: lesson, against: token) else { return nil }
                return (lesson, rank)
            }
            .sorted {
                if $0.rank != $1.rank { return $0.rank < $1.rank }
                return $0.lesson.name.localizedCaseInsensitiveCompare($1.lesson.name) == .orderedAscending
            }
            .prefix(limit)

        guard !matches.isEmpty else {
            return "No lessons matched \"\(query)\"."
        }
        let files = LessonFileTitles(in: modelContext)
        let needs = LessonPrerequisiteNames(for: matches.map(\.lesson), in: modelContext)
        return matches
            .map { "- \(describeLesson($0.lesson))\(files.suffix(for: $0.lesson))\(needs.suffix(for: $0.lesson))" }
            .joined(separator: "\n")
    }

    /// Lower ranks sort first: exact name, then a name containing the term,
    /// then its filing. `nil` means the lesson does not match at all.
    private static func matchRank(of lesson: CDLesson, against token: String) -> Int? {
        let name = lesson.name.folded()
        if name == token { return 0 }
        if name.contains(token) { return 1 }
        let filing = "\(lesson.area) \(lesson.sequence) \(lesson.section)".folded()
        if filing.contains(token) { return 2 }
        return nil
    }

    static func describeLesson(_ lesson: CDLesson) -> String {
        let filing = [lesson.area.trimmed(), lesson.sequence.trimmed()]
            .filter { !$0.isEmpty }
            .joined(separator: " › ")
        let id = lesson.id?.uuidString ?? "unknown"
        let key: String = lesson.isTeacherNote ? " (note for you)" : lesson.isKeyLesson ? " (key lesson)" : ""
        let base = filing.isEmpty
            ? "[lesson id=\(id)] \(lesson.name)\(key)"
            : "[lesson id=\(id)] \(lesson.name) — \(filing)\(key)"
        // The printed work list's words (schema 29), only when set, so a
        // lesson without them reads as it always has.
        var printed: [String] = []
        if let nickname = lesson.nickname?.trimmed(), !nickname.isEmpty { printed.append("nickname \"\(nickname)\"") }
        if let line = lesson.practiceLine?.trimmed(), !line.isEmpty { printed.append("practice line \"\(line)\"") }
        // Materials (what "Ready for <day>" lists to set out), only when set.
        let materials = lesson.materialsItems
        if !materials.isEmpty { printed.append("materials: \(materials.joined(separator: "; "))") }
        return printed.isEmpty ? base : base + " · " + printed.joined(separator: " · ")
    }

    // MARK: - Lesson Resolution

    /// Resolves a lesson by id, then by exact name, then by a unique partial
    /// name match. Ambiguity is reported with the candidates so the model can
    /// ask the guide which lesson they mean rather than filing the wrong one.
    static func resolveLessonReference(
        _ reference: String, in modelContext: NSManagedObjectContext
    ) throws -> CDLesson {
        try LessonReferences(in: modelContext).resolve(reference)
    }

    /// Resolves the lesson references of one tool call. An id is a point read
    /// (`object(_:id:)`, one row); a name needs the whole lesson table, which
    /// is read once for the call however many names it carries. Batch tools
    /// resolve every item before writing anything, so every reference sees the
    /// table exactly as a fresh read would have shown it.
    final class LessonReferences {
        private let modelContext: NSManagedObjectContext
        private var table: [CDLesson]?
        /// Whole-table reads this resolver has made — 0 or 1.
        private(set) var tableReads = 0

        /// `table` is the unsorted lesson table when the caller has already
        /// read it, so no reference needs another read.
        init(in modelContext: NSManagedObjectContext, table: [CDLesson]? = nil) {
            self.modelContext = modelContext
            self.table = table
        }

        func resolve(_ reference: String) throws -> CDLesson {
            if let id = UUID(uuidString: reference) {
                // The table's first row with the id when it is already read,
                // as the whole-table read found it; otherwise a point read.
                let match: CDLesson? = if let table {
                    table.first { $0.id == id }
                } else {
                    modelContext.object(CDLesson.self, id: id)
                }
                guard let lesson = match, !lesson.isRetired else {
                    // A lesson merged into another is never recorded or planned again.
                    if let retired = match ?? modelContext.object(CDLesson.self, id: id), retired.isRetired {
                        throw MCPToolError(MCPNotebookTools.mergedLessonMessage(retired))
                    }
                    throw MCPToolError("No lesson with id \(reference) was found.")
                }
                return lesson
            }

            let token = reference.folded()
            guard !token.isEmpty else {
                throw MCPToolError("A lesson name or id is required.")
            }

            let lessons = loadTable()
            for candidates in [lessons.filter { $0.name.folded() == token },
                               lessons.filter { $0.name.folded().contains(token) }] {
                if candidates.count == 1, let lesson = candidates.first { return lesson }
                if candidates.count > 1 {
                    throw MCPToolError(
                        MCPNotebookTools.ambiguityMessage(reference: reference, candidates: candidates)
                    )
                }
            }

            throw MCPToolError(
                "No lesson matching \"\(reference)\" is in the curriculum. "
                    + "Use find_lessons to search, and ask the guide if nothing fits."
            )
        }

        /// The lesson table, less the lessons merged into another (`isRetired`):
        /// a retired twin left in it would make every name its kept twin
        /// answers to ambiguous.
        private func loadTable() -> [CDLesson] {
            if let table { return table }
            let lessons = modelContext.safeFetch(CDFetchRequest(CDLesson.self)).filter { !$0.isRetired }
            table = lessons
            tableReads += 1
            return lessons
        }
    }

    /// What a tool says when it is handed a lesson merged into another: the
    /// lesson to use instead.
    static func mergedLessonMessage(_ retired: CDLesson) -> String {
        guard let kept = LessonRetirement.destination(of: retired), kept !== retired else {
            return "\(retired.name) was merged into another lesson and is no longer used."
        }
        return "\(retired.name) was merged into \(describeLesson(kept)). Use that lesson."
    }

    private static func ambiguityMessage(reference: String, candidates: [CDLesson]) -> String {
        let list = candidates.prefix(8).map { describeLesson($0) }.joined(separator: "\n")
        return "More than one lesson matches \"\(reference)\". Ask which one the guide means:\n\(list)"
    }
}
