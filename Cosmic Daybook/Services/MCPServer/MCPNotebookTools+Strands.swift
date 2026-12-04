//
//  MCPNotebookTools+Strands.swift
//  Cosmic Daybook
//
//  `set_strand` (plan "Library essentials", Step 3): one strand (an area's
//  sub-area, a `CDStrand` since schema 26) changed for Up next. It sets which
//  upper elementary children follow it (their current strand in its
//  subject, as Today's strand picker sets it), switches it to Whole class
//  for now or back to small groups (Settings › Up next's switch), and
//  renames it, keeping its id, so its place in the area and the children who
//  follow it stay. Every write goes through the app's own path:
//  `StrandService` and `UpNextLedger.withPickRecords`.
//

import CoreData
import Foundation

extension MCPNotebookTools {

    static func setStrandTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "set_strand",
            title: "Set Strand",
            description: "Change one strand (an area's sub-area, as find_lessons lists it) for Up next. "
                + "students: upper elementary children who follow it from now, as their current strand in "
                + "its subject (replacing the one they had there); a History strand counts as Geography "
                + "unless counts_as says Biology. whole_class_for_now: true gives the strand's next lesson "
                + "to every child who hasn't had it, as one card; false goes back to small groups. "
                + "rename_to: a new name for the strand and every lesson in it; its place in the area and "
                + "the children who follow it stay. Give at least one of the three. Returns what changed.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "area": ["type": "string", "description": "The strand's area, e.g. \"Math\""],
                    "strand": ["type": "string", "description": "The strand (sub-area) name, e.g. \"Fractions\""],
                    "students": [
                        "type": "array", "items": ["type": "string"],
                        "description": "Children's names (full, short or first) or ids who follow the strand now"
                    ],
                    "counts_as": [
                        "type": "string", "enum": ["geography", "biology"],
                        "description": "For a History strand picked for students: the subject it counts as"
                    ],
                    "whole_class_for_now": [
                        "type": "boolean",
                        "description": "true: whole class for now; false: small groups"
                    ],
                    "rename_to": ["type": "string", "description": "A new name for the strand"]
                ],
                "required": ["area", "strand"]
            ],
            annotations: .idempotentWrite,
            handler: { arguments in
                try undoingOnFailure(context()) { try setStrand(arguments, in: $0) }
            }
        )
    }

    private static func setStrand(
        _ arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> String {
        let students = try stringArrayArgument(arguments, "students").map {
            try resolveStudentReference($0, in: modelContext)
        }
        let wholeClass = arguments["whole_class_for_now"]?.boolValue
        let newName = nonEmpty(arguments["rename_to"]?.stringValue)
        guard !students.isEmpty || wholeClass != nil || newName != nil else {
            throw MCPToolError("Give students, whole_class_for_now or rename_to: there is nothing to change.")
        }
        let strand = try resolveStrand(arguments, in: modelContext)
        let oldName = strand.name
        var lines: [String] = []

        if let newName {
            let count: Int
            do {
                count = try StrandService.rename(strand, to: newName)
            } catch {
                throw MCPToolError(error.errorDescription ?? "The strand couldn't be renamed.")
            }
            lines.append("Renamed \(strand.area) › \(oldName) to \(strand.name) (\(count) lesson(s) moved with it); "
                + "its place in the area and the children who follow it stay.")
        }
        if let wholeClass {
            let changed = !StrandService.setWholeClassForNow(wholeClass, for: [strand]).isEmpty
            let label = "\(strand.area) › \(strand.name)"
            lines.append(wholeClass
                ? "\(label) is whole class for now: its next lesson goes to every child who hasn't had it, "
                    + "as one card\(changed ? "" : " (it already was)")."
                : "\(label) is back to small groups\(changed ? "" : " (it already was)").")
        }
        if !students.isEmpty {
            lines.append(try pickStrand(strand, for: students, arguments: arguments, in: modelContext))
        }

        guard modelContext.safeSave() else { throw MCPToolError("The change could not be saved.") }
        if newName != nil {
            // Older builds read the order and the picks by name.
            FilterOrderStore.renameStoredSequence(oldName, to: strand.name, in: strand.area)
            let childIDs = DataQueryService(context: modelContext)
                .fetchAllStudents(excludeTest: false, excludeWithdrawn: false).compactMap { $0.id?.uuidString }
            UpNextLedger.synced.renameStrandInStoredPicks(
                area: strand.area, from: oldName, to: strand.name, childIDs: childIDs
            )
        }
        return lines.joined(separator: "\n")
    }

    /// The strand `area` and `strand` name, made from its lessons when an
    /// older build filed them before strands were records.
    private static func resolveStrand(
        _ arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> CDStrand {
        let lessons = allCurriculumLessons(in: modelContext)
        let area = try resolveArea(try requireString(arguments, "area"), from: lessons)
        let reference = try requireString(arguments, "strand")
        guard !isUngroupedLabel(reference) else {
            throw MCPToolError("Lessons filed under no sub-area aren't a strand. Name a sub-area of \(area).")
        }
        let name = try resolveSequence(reference, inArea: area, from: lessons)
        let index = StrandService.Index(context: modelContext)
        for lesson in lessonsInSequence(name, area: area, from: lessons) {
            StrandService.assign(lesson, index: index)
        }
        guard let strand = index.strand(area: area, name: name) else {
            throw MCPToolError("\(area) › \(name) has no strand record and none could be made.")
        }
        return strand
    }

    /// Makes `strand` the children's current strand in its subject.
    private static func pickStrand(
        _ strand: CDStrand, for students: [CDStudent], arguments: [String: JSONValue],
        in modelContext: NSManagedObjectContext
    ) throws -> String {
        let isHistory = UpNextSubject.isHistory(strand.area)
        let countsAs = arguments["counts_as"]?.stringValue.flatMap(UpNextSubject.init(rawValue:))
        guard let subject = isHistory ? (countsAs ?? .geography) : UpNextSubject.subject(forArea: strand.area)
        else {
            let planned = UpNextSubject.allCases.map(\.title).joined(separator: ", ")
            throw MCPToolError("Up next plans \(planned) (and History); \(strand.area) isn't one of them.")
        }
        let ledger = UpNextLedger.synced.withPickRecords(in: modelContext)
        let picked = [UpNextStrand(area: strand.area, sequence: strand.name)]
        for student in students {
            guard let id = student.id?.uuidString else { continue }
            ledger.setStrands(picked, subject: subject, for: id)
        }
        let today = AppCalendar.startOfDay(Date())
        if UpNextLedger.synced.written(on: today) != nil { UpNextLedger.synced.requestTopUp(on: today) }
        let names = students.map(\.shortName).sorted().joined(separator: ", ")
        return "\(names) now follow\(students.count == 1 ? "s" : "") \(strand.area) › \(strand.name) "
            + "in \(subject.title)."
    }
}
