//
//  MCPNotebookTools+Parsha.swift
//  Cosmic Daybook
//
//  The Jewish school add-on over MCP (plan "Jewish school add-on", step 7).
//  `parsha_week` reads one week as the This week sheet shows it, or one
//  lesson's links; `update_lesson`'s parsha_link / parsha_unlink write a
//  link through `ParshaConnectionService`, the lesson page's own writer.
//  One new tool: the write rides on update_lesson, which already edits a
//  lesson in place.
//

import CoreData
import Foundation

extension MCPNotebookTools {

    static func parshaTools(context: @escaping MCPContextProvider) -> [MCPToolDefinition] {
        [parshaWeekTool(context: context)]
    }

    // MARK: - parsha_week

    static func parshaWeekTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "parsha_week",
            title: "Parsha Week",
            description: "The Jewish school add-on's This week: for the week holding date (default today), "
                + "the parsha and its passage and topics, the guide's lessons linked to it or to a chag that "
                + "week (each with its note and whether it is given, planned or not planned), the chagim and "
                + "Rosh Chodesh coming up, and Hebrew birthdays. With lesson, that lesson's links instead. "
                + "Link or unlink a lesson with update_lesson's parsha_link and parsha_unlink. Read only.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "date": ["type": "string", "description": "Any day of the week, YYYY-MM-DD; default today"],
                    "lesson": ["type": "string", "description": "A lesson id or exact name: list its links"]
                ]
            ],
            annotations: .readOnly,
            handler: { arguments in
                let modelContext = context()
                if let reference = nonEmpty(arguments["lesson"]?.stringValue) {
                    return describeLinks(of: try resolveLessonReference(reference, in: modelContext))
                }
                let day = try dayArgument(arguments, "date") ?? Date()
                let model = ThisWeekModel.load(
                    week: JewishWeek(containing: day),
                    includesBirthdays: JudaicAddOnSettings.shared.flags.hebrewBirthdays, in: modelContext
                )
                return describeWeek(model)
            }
        )
    }

    static func describeLinks(of lesson: CDLesson) -> String {
        let links = ParshaConnectionService.connections(of: lesson)
        guard !links.isEmpty else { return "\(describeLesson(lesson)) has no parsha or chag links." }
        let lines = links.map { link -> String in
            let season = ParshaLinkKey.season(of: link.key).map { " (\($0))" } ?? ""
            let note = link.note.map { ": \($0)" } ?? ""
            return "- \(ParshaLinkKey.name(of: link.key)) [key \(link.key)]\(season)\(note)"
        }
        return "\(describeLesson(lesson)) is linked to:\n" + lines.joined(separator: "\n")
    }

    static func describeWeek(_ model: ThisWeekModel) -> String {
        let week = model.week
        var lines = ["Week of \(week.dateRange)" + (week.hebrewRange.map { " (\($0))" } ?? "") + ": \(week.title)"]
        if let metadata = model.metadata {
            lines.append("Passage: \(metadata.passageRange)")
            lines.append("Topics: " + metadata.topics.joined(separator: "; "))
        }
        if model.linked.isEmpty {
            lines.append("No lessons are linked to this week.")
        } else {
            lines.append("Lessons that connect:")
            lines += model.linked.map { "- \(describeLesson($0.lesson)) · \($0.detail)" }
        }
        if !model.coming.isEmpty {
            lines.append("Coming up:")
            lines += model.coming.map { "- \($0.when): \($0.what)" }
        }
        if !model.birthdays.isEmpty {
            lines.append("Hebrew birthdays:")
            lines += model.birthdays.map {
                "- \($0.name): \($0.hebrewDay), \(isoDay.string(from: $0.day))"
                    + ($0.bornAfterSunset ? " (born after sunset)" : "")
            }
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - update_lesson's links

    static let parshaLinkSchema: JSONValue = [
        "type": "string",
        "description": .string("Link the lesson to a parsha or chag, by name (\"Miketz\", \"Chanukah\") or "
            + "key; it then shows in that week's This week. Again with a new parsha_note changes the note")
    ]
    static let parshaNoteSchema: JSONValue = [
        "type": "string", "description": "With parsha_link: how the lesson connects that week"
    ]
    static let parshaUnlinkSchema: JSONValue = [
        "type": "string", "description": "Remove the lesson's link to this parsha or chag"
    ]

    /// Applies parsha_link / parsha_unlink; the change log's words, or nil
    /// when neither was passed.
    static func applyParshaLinks(
        _ arguments: [String: JSONValue], to lesson: CDLesson, in modelContext: NSManagedObjectContext
    ) throws -> String? {
        var changes: [String] = []
        if let text = nonEmpty(arguments["parsha_unlink"]?.stringValue) {
            let key = try parshaKey(text)
            guard ParshaConnectionService.unlink(lesson, from: key, in: modelContext) else {
                throw MCPToolError(
                    "\(lesson.name) isn't linked to \(ParshaLinkKey.name(of: key)). Nothing was changed."
                )
            }
            changes.append("unlinked from \(ParshaLinkKey.name(of: key))")
        }
        if let text = nonEmpty(arguments["parsha_link"]?.stringValue) {
            let key = try parshaKey(text)
            do {
                let result = try ParshaConnectionService.link(
                    lesson, to: key, note: arguments["parsha_note"]?.stringValue, in: modelContext
                )
                changes.append(result.isNew ? "linked to \(ParshaLinkKey.name(of: key))"
                    : "link to \(ParshaLinkKey.name(of: key)) kept, note updated")
            } catch let error as ParshaConnectionService.LinkError {
                throw MCPToolError(error.message + " Nothing was changed.")
            }
        }
        return changes.isEmpty ? nil : changes.joined(separator: "; ")
    }

    private static func parshaKey(_ text: String) throws -> String {
        guard let key = ParshaLinkKey.resolve(text) else {
            throw MCPToolError("\"\(text)\" isn't a parsha or a chag the notebook knows. Use a parsha's name "
                + "(\"Miketz\", \"Vayakhel-Pekudei\") or a chag: "
                + ChagCalendar.all.map(\.name).joined(separator: ", ") + ".")
        }
        return key
    }
}
