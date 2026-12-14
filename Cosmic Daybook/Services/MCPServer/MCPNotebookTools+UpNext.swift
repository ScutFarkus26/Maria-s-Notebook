//
//  MCPNotebookTools+UpNext.swift
//  Cosmic Daybook
//
//  The Up next trial over MCP, so Claude's mornings read the same rotation
//  Today shows: `up_next` (today's lessons, the rest of the week, the week
//  grid and anything waiting on Danny), `set_target` (Plan a lesson) and
//  `mark_ready` (a lesson ready for some children, for "When ready" subjects
//  such as Language; the same Inbox plan the app's Mark ready makes).
//
//  `up_next` only reads: it never does the morning write, which stays with
//  the app's Today. `set_target` makes an ordinary plan through
//  `UpNextTargetWriter`, the sheet's own path.
//

import CoreData
import Foundation

extension MCPNotebookTools {

    static func upNextTools(context: @escaping MCPContextProvider) -> [MCPToolDefinition] {
        [
            upNextTool(context: context), setTargetTool(context: context), markReadyTool(context: context),
            presentAgainTool(context: context), keepTogetherTool(context: context),
            setStrandTool(context: context), upNextExceptionsTool(context: context),
            upNextSettingsTool(context: context)
        ] + runningListTools(context: context)
    }

    // MARK: - up_next

    static func upNextTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "up_next",
            title: "Up Next",
            description: "The Up next rotation (trial) for the upper elementary children: today's lessons "
                + "by morning and afternoon, who is first in line next, the rest of the week (a preview, "
                + "never written), each child's subjects over the last five school days, and anything "
                + "waiting on the guide (plans not recorded, subjects with no strand, questions). Read only.",
            inputSchema: ["type": "object", "properties": [:]],
            annotations: .readOnly,
            handler: { _ in
                let modelContext = context()
                let loaded = UpNextLoader(
                    context: modelContext, ledger: UpNextLedger.synced.withRecords(in: modelContext)
                ).load()
                guard loaded.isSchoolDay else { return "Today is not a school day, so Up next has nothing planned." }
                return describeUpNext(UpNextEngine.plan(loaded.input), loaded: loaded) + "\n"
                    + describeRunningList(in: modelContext).joined(separator: "\n")
            }
        )
    }

    /// Names for the read's lines.
    private struct UpNextWords {
        let input: UpNextInput
        let names: [String: String]

        init(_ input: UpNextInput) {
            self.input = input
            names = Dictionary(input.children.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        }

        func lesson(_ id: String) -> String { input.lessons[id]?.name ?? "a lesson" }
        func who(_ ids: [String]) -> String { ids.compactMap { names[$0] }.sorted().joined(separator: ", ") }
    }

    private static func describeUpNext(_ result: UpNextResult, loaded: UpNextLoader.Loaded) -> String {
        let words = UpNextWords(loaded.input)
        return (describeToday(result, words: words) + describeWaiting(result, words: words)
            + describeGrid(result, words: words)).joined(separator: "\n")
    }

    private static func describeToday(_ result: UpNextResult, words: UpNextWords) -> [String] {
        let input = words.input
        let lesson = words.lesson
        let who = words.who
        var lines = ["Up next for \(dayString(input.today)) (\(weekdayName(input.today)))"
            + (input.todayWritten ? ", on the calendar" : ", not yet on the calendar") + ":"]
        for half in UpNextHalf.allCases {
            let picks = result.today.picks(in: half)
            guard !picks.isEmpty else { continue }
            lines.append("\(half.title):")
            for pick in picks {
                var tags = [pick.subject.title]
                if pick.isTarget { tags.append("target") }
                if pick.isWholeClass { tags.append("whole class for now") }
                if pick.isGiven { tags.append("given") }
                lines.append("- \(lesson(pick.lessonID)) (\(tags.joined(separator: ", "))): \(who(pick.children))")
                lines += pick.notes.map { "  \($0)" }
            }
        }
        if result.today.picks.isEmpty { lines.append("No lessons today.") }
        if !result.today.firstInLineNext.isEmpty {
            lines.append("First in line next school day: \(who(result.today.firstInLineNext)).")
        }
        lines.append("Rest of the week (preview):")
        for day in result.preview {
            let list = day.picks.map { "\(lesson($0.lessonID)) for \(who($0.children))" }
            lines.append("- \(dayString(day.day)): " + (list.isEmpty ? "nothing" : list.joined(separator: "; ")))
        }
        return lines
    }

    private static func describeWaiting(_ result: UpNextResult, words: UpNextWords) -> [String] {
        let input = words.input
        let lesson = words.lesson
        let who = words.who
        var lines: [String] = []
        let unrecorded = input.unrecordedPlans.filter { $0.day < input.today }
        if !unrecorded.isEmpty {
            lines.append("Not recorded (ask the guide whether they were given):")
            lines += unrecorded.map { "- \(dayString($0.day)): \(lesson($0.lessonID)) for \(who($0.children))" }
        }
        for subject in UpNextSubject.allCases {
            if let missing = result.noStrand[subject], !missing.isEmpty {
                lines.append("\(subject.title) has no strand for: \(who(missing)).")
            }
        }
        for flag in result.flags {
            let name = words.names[flag.childID] ?? "A child"
            lines.append(flag.kind == .notReadyAgain
                ? "\(name) was not ready for \(lesson(flag.lessonID)) twice."
                : "\(name) may need \(lesson(flag.lessonID)) one-on-one.")
        }
        return lines
    }

    private static func describeGrid(_ result: UpNextResult, words: UpNextWords) -> [String] {
        var lines = ["Week grid (last five school days):"]
        for child in words.input.children {
            let cells = UpNextSubject.allCases.map { "\($0.title) \(gridWord(result.grid[child.id]?[$0]))" }
            let name = child.isAdolescent ? "\(child.name) (adolescent)" : child.name
            lines.append("- \(name): " + cells.joined(separator: ", "))
        }
        return lines
    }

    private static func gridWord(_ cell: UpNextGridCell?) -> String {
        switch cell {
        case .given(let day): "given \(dayString(day))"
        case .today: "today"
        case .preview(let day): "due \(dayString(day))"
        case .notRecorded(let day): "not recorded \(dayString(day))"
        case .pickStrand, nil: "no strand"
        case .waiting: "waiting"
        case .nothingReady: "nothing ready"
        case .wholeClass: "whole class"
        case .notPlanned: "not planned"
        }
    }

    // MARK: - set_target

    static func setTargetTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "set_target",
            title: "Set Up Next Target",
            description: "Plan a lesson for some upper elementary children on a day the guide aims for. "
                + "It goes on the calendar as an ordinary plan; Up next gives it first that day, counts it "
                + "toward their subject, and plans the rest of the week around it. A History lesson counts "
                + "as Geography unless counts_as says Biology.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "lesson": ["type": "string", "description": "Lesson id or name"],
                    "students": [
                        "type": "array", "items": ["type": "string"],
                        "description": "Children's names (full, short or first)"
                    ],
                    "date": ["type": "string", "description": "The day to aim for, YYYY-MM-DD"],
                    "counts_as": [
                        "type": "string", "enum": ["geography", "biology"],
                        "description": "No longer used: History is its own subject. Accepted and ignored."
                    ],
                    "confirm": [
                        "type": "boolean",
                        "description": .string("Only after the guide says yes: plan it even when a child "
                            + "already has two of the teacher's plans that day")
                    ]
                ],
                "required": ["lesson", "students", "date"]
            ],
            annotations: .write,
            handler: { arguments in try setTarget(arguments, in: context()) }
        )
    }

    private static func setTarget(
        _ arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> String {
        let lesson = try resolveLessonReference(try requireString(arguments, "lesson"), in: modelContext)
        let students = try stringArrayArgument(arguments, "students").map {
            try resolveStudent(named: $0, in: modelContext)
        }
        guard let day = try dayArgument(arguments, "date"), let lessonID = lesson.id else {
            throw MCPToolError("Missing required argument: date")
        }
        let start = AppCalendar.startOfDay(day)
        guard SchoolDayChecker.isSchoolDay(start, using: modelContext) else {
            throw MCPToolError("\(dayString(start)) is not a school day. Pick a day school is open.")
        }
        // `counts_as` is still accepted and no longer read: History is its own subject (2026-12-11).
        if arguments["confirm"]?.boolValue != true,
           let question = try halfDayQuestion(lesson: lesson, students: students, day: start, in: modelContext) {
            throw MCPToolError(
                question + " Nothing was planned. Ask the teacher; if they say yes, call set_target again "
                    + "with confirm: true."
            )
        }
        do {
            let plan = try UpNextTargetWriter.add(
                lessonID: lessonID, children: students.compactMap(\.id), day: start,
                countsAs: nil, context: modelContext
            )
            let names = students.map(\.shortName).joined(separator: ", ")
            return "Planned \(lesson.name) for \(names) on \(dayString(start)) "
                + "[presentation id=\(plan.id?.uuidString ?? "")]."
        } catch {
            throw MCPToolError((error as? LocalizedError)?.errorDescription ?? "Couldn't save the plan.")
        }
    }

    /// `UpNextHalfDayCheck` for a plan on `day`: the children's other
    /// presentations planned that day (not given).
    private static func halfDayQuestion(
        lesson: CDLesson, students: [CDStudent], day: Date, in modelContext: NSManagedObjectContext
    ) throws -> String? {
        guard UpNextSettingsStore.settings(for: day).warnTwoInHalf else { return nil }
        let ids = students.compactMap { $0.id?.uuidString.uppercased() }
        let next = AppCalendar.shared.date(byAdding: .day, value: 1, to: day) ?? day
        let request = NSFetchRequest<CDLessonAssignment>(entityName: "LessonAssignment")
        request.predicate = NSPredicate(
            format: "scheduledFor >= %@ AND scheduledFor < %@", day as NSDate, next as NSDate
        )
        // Danny's own plans only, as the Plan a Lesson sheet counts them:
        // today's lessons Up next wrote itself don't ask.
        let today = AppCalendar.shared.startOfDay(for: Date())
        let written = AppCalendar.shared.startOfDay(for: day) == today
            ? UpNextLedger.synced.withRecords(in: modelContext).written(on: today) ?? [] : []
        let plans = try modelContext.fetch(request).filter { plan in
            !plan.isPresented && plan.lessonID != lesson.id?.uuidString
                && !written.contains(plan.id?.uuidString ?? "")
        }
        let thatDay = plans.map { plan in
            (lessonName: plan.lesson?.name ?? "another lesson", children: Set(AwayDay.keys(plan.resolvedStudentIDs)))
        }
        let names = Dictionary(students.compactMap { student in
            student.id.map { ($0.uuidString.uppercased(), student.shortName) }
        }, uniquingKeysWith: { first, _ in first })
        let exceptions = UpNextLedger.synced.forClass(of: modelContext).withRecords(in: modelContext).exceptions
        return UpNextHalfDayCheck.question(
            planning: lesson.name, children: ids, plansThatDay: thatDay, names: names,
            allowed: UpNextException.mayDoubleUp(exceptions, on: day, calendar: AppCalendar.shared)
        )
    }

    // MARK: - mark_ready

    static func markReadyTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "mark_ready",
            title: "Mark Lesson Ready",
            description: "Mark a lesson ready for some children (for example from their writing): it goes in "
                + "the Inbox for them, with no day, exactly as the app's Mark ready does. In a \"When ready\" "
                + "subject (Language by default) Up next then gives it to them in turn with their other "
                + "subjects, grouping children ready for the same lesson. Children it is already ready or "
                + "planned for are left as they are.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "lesson": ["type": "string", "description": "Lesson id or name"],
                    "students": [
                        "type": "array", "items": ["type": "string"],
                        "description": "Children's names (full, short or first)"
                    ]
                ],
                "required": ["lesson", "students"]
            ],
            annotations: .write,
            handler: { arguments in try markReady(arguments, in: context()) }
        )
    }

    private static func markReady(
        _ arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> String {
        let lesson = try resolveLessonReference(try requireString(arguments, "lesson"), in: modelContext)
        let students = try stringArrayArgument(arguments, "students").map {
            try resolveStudent(named: $0, in: modelContext)
        }
        guard let lessonID = lesson.id else {
            throw MCPToolError("\"\(lesson.name)\" has no saved identifier.")
        }
        do {
            let marked = try UpNextReadyWriter.markReady(
                lessonID: lessonID, children: students.compactMap(\.id), context: modelContext
            )
            let already = Set(marked.already)
            let newNames = students.filter { $0.id.map { !already.contains($0) } ?? false }.map(\.shortName)
            let oldNames = students.filter { $0.id.map(already.contains) ?? false }.map(\.shortName)
            var lines: [String] = []
            if let plan = marked.plan {
                lines.append("\(lesson.name) is ready for \(newNames.joined(separator: ", ")) "
                    + "[presentation id=\(plan.id?.uuidString ?? "")].")
            }
            if !oldNames.isEmpty {
                lines.append("Already ready or planned for \(oldNames.joined(separator: ", ")); left as it was.")
            }
            return lines.joined(separator: " ")
        } catch {
            throw MCPToolError((error as? LocalizedError)?.errorDescription ?? "Couldn't mark the lesson ready.")
        }
    }

    // MARK: - present_again

    static func presentAgainTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "present_again",
            title: "Present a Lesson Again",
            description: "Flag a lesson to present again to some children, as Present again or Struggling: "
                + "Up next offers it to them first in its subject, ahead of their next lesson, until it is "
                + "given to them again. clear: true takes the flag off.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "lesson": ["type": "string", "description": "Lesson id or name"],
                    "students": [
                        "type": "array", "items": ["type": "string"],
                        "description": "Children's names (full, short or first)"
                    ],
                    "struggling": ["type": "boolean", "description": "Flag it as Struggling (default false)"],
                    "clear": ["type": "boolean", "description": "Take the flag off instead (default false)"]
                ],
                "required": ["lesson", "students"]
            ],
            annotations: .write,
            handler: { arguments in try presentAgain(arguments, in: context()) }
        )
    }

    private static func presentAgain(
        _ arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> String {
        let lesson = try resolveLessonReference(try requireString(arguments, "lesson"), in: modelContext)
        let students = try stringArrayArgument(arguments, "students").map {
            try resolveStudent(named: $0, in: modelContext)
        }
        guard let lessonID = lesson.id, !students.isEmpty else {
            throw MCPToolError("Give a saved lesson and at least one child.")
        }
        let struggling = arguments["struggling"]?.boolValue ?? false
        let clear = arguments["clear"]?.boolValue ?? false
        let ledger = UpNextLedger.synced.withRecords(in: modelContext)
        let today = AppCalendar.startOfDay(Date())
        for student in students {
            guard let id = student.id else { continue }
            ledger.setPresentAgain(
                !clear, childID: id.uuidString, lessonID: lessonID.uuidString, on: today, struggling: struggling
            )
        }
        guard !modelContext.hasChanges || modelContext.safeSave() else {
            throw MCPToolError("The change could not be saved.")
        }
        let names = students.map(\.shortName).joined(separator: ", ")
        if clear { return "\(lesson.name) is no longer flagged to present again for \(names)." }
        return "\(lesson.name) is flagged \(struggling ? "Struggling" : "Present again") for \(names): "
            + "Up next offers it to them first until it is given again."
    }

    // MARK: - keep_together

    static func keepTogetherTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "keep_together",
            title: "Keep Children Together or Apart",
            description: "The teacher's keep together / keep apart pairs, read by Up next when it forms groups: two "
                + "kept apart are never in one small group (whole-class lessons and Biology, Geography and "
                + "History take everyone), two kept together go in the same group when a lesson is "
                + "split. Give two students and how (together, apart, or clear to remove the pair). With no "
                + "students, lists the pairs and the changes the teacher made by hand to Up next's groups lately.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "students": [
                        "type": "array", "items": ["type": "string"],
                        "description": "Exactly two children's names, or none to list"
                    ],
                    "how": ["type": "string", "enum": ["together", "apart", "clear"]]
                ]
            ],
            annotations: .write,
            handler: { arguments in try keepTogether(arguments, in: context()) }
        )
    }

    private static func keepTogether(
        _ arguments: [String: JSONValue], in modelContext: NSManagedObjectContext
    ) throws -> String {
        let ledger = UpNextLedger.synced.withRecords(in: modelContext)
        let students = try stringArrayArgument(arguments, "students").map {
            try resolveStudent(named: $0, in: modelContext)
        }
        let all = DataQueryService(context: modelContext).fetchAllStudents(excludeWithdrawn: false)
        let names = Dictionary(
            all.compactMap { student in student.id.map { ($0.uuidString.uppercased(), student.shortName) } },
            uniquingKeysWith: { first, _ in first }
        )
        let name = { (id: String) in names[id.uppercased()] ?? "A child" }
        guard !students.isEmpty else {
            var lines = ledger.pairs.map { "\(name($0.first)) and \(name($0.second)): \($0.kind.title.lowercased())." }
            if lines.isEmpty { lines.append("No pairs set.") }
            let swaps = ledger.swaps.suffix(20)
            if !swaps.isEmpty {
                lines.append("Changes to Up next's groups by hand, latest last:")
                lines += swaps.map {
                    "\(UpNextLedger.dayString($0.day)): \(name($0.childID)) \($0.added ? "added to" : "taken off") "
                        + "a group [presentation id=\($0.planID)]"
                }
            }
            return lines.joined(separator: "\n")
        }
        guard students.count == 2, let one = students[0].id, let other = students[1].id, one != other else {
            throw MCPToolError("Give exactly two different children.")
        }
        guard let how = arguments["how"]?.stringValue else {
            throw MCPToolError("Say how: together, apart or clear.")
        }
        let pair = UpNextPair(how == "together" ? .together : .apart, one.uuidString, other.uuidString)
        guard ["together", "apart", "clear"].contains(how) else {
            throw MCPToolError("how is together, apart or clear.")
        }
        ledger.setPair(pair, on: how != "clear")
        guard !modelContext.hasChanges || modelContext.safeSave() else {
            throw MCPToolError("The change could not be saved.")
        }
        let both = "\(students[0].shortName) and \(students[1].shortName)"
        switch how {
        case "clear": return "\(both) are no longer kept together or apart."
        case "together": return "\(both) are kept together: in the same group when a lesson is split."
        default: return "\(both) are kept apart: never in one small group."
        }
    }
}
