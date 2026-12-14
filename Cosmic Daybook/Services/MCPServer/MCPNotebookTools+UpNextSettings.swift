//
//  MCPNotebookTools+UpNextSettings.swift
//  Cosmic Daybook
//
//  `up_next_settings` (plan "Up next in three layers", step 7): Claude reads
//  the basics and More rules of Settings › Up next, proposes a change to one
//  of them (only when the teacher allowed it; the teacher OKs it in the app,
//  so it never applies a setting itself), or leaves an idea the blocks can't
//  say. Proposals and ideas are kept as records only (`UpNextLedger+Assistant`).
//

import CoreData
import Foundation

extension MCPNotebookTools {

    /// One setting Claude may propose a change to.
    private struct ProposableSetting {
        let key: String
        let title: String
        /// The numbers it takes; nil for an on/off setting.
        let range: ClosedRange<Int>?
        let change: (inout UpNextSettings, Int) -> Void

        static func number(
            _ key: String, _ title: String, _ range: ClosedRange<Int>,
            _ change: @escaping (inout UpNextSettings, Int) -> Void
        ) -> ProposableSetting {
            ProposableSetting(key: key, title: title, range: range, change: change)
        }

        /// An on/off setting: 1 is on, 0 is off.
        static func flag(
            _ key: String, _ title: String, _ change: @escaping (inout UpNextSettings, Bool) -> Void
        ) -> ProposableSetting {
            ProposableSetting(key: key, title: title, range: nil, change: { settings, value in
                change(&settings, value != 0)
            })
        }
    }

    private static let proposableSettings: [ProposableSetting] = [
        .number("largest_group", "Largest group", 1...12) { $0.largestGroup = $1 },
        .number("best_group_from", "Best size from", 1...12) { $0.bestGroupFrom = $1 },
        .number("wait_for_group_days", "Hold a lone child (school days)", 0...5) { $0.waitForGroupDays = $1 },
        .number("postpones", "Wait for absent children (school days)", 0...3) { $0.postpones = $1 },
        .number("not_ready_flag", "Ask after not ready (times)", 1...5) { $0.notReadyFlag = $1 },
        .number("group_waits_days", "Group waits for not ready (days)", 0...5) { $0.groupWaitsDays = $1 },
        .flag("child_limit_on", "No child goes too long without a lesson") { $0.childLimitOn = $1 },
        .number("child_limit_days", "Days without a lesson", 1...10) { $0.childLimitDays = $1 },
        .number("strand_limit_weeks", "No strand waits more than (weeks)", 1...8) { $0.strandLimitWeeks = $1 },
        .flag("practice_first", "Practice before the next lesson") { $0.practiceFirst = $1 },
        .number("practice_stale_days", "Practice untouched (days)", 1...30) { $0.practiceStaleDays = $1 },
        .flag("use_prerequisites", "Wait for prerequisites") { $0.usePrerequisites = $1 },
        .number("big_group_share", "Big subjects as one group when due for (percent)", 10...100) {
            $0.bigGroupShare = $1
        },
        .flag("one_per_half", "One lesson a half day") { $0.onePerHalf = $1 },
        .flag("second_other_subject", "Second lesson in another subject") { $0.secondOtherSubject = $1 },
        .flag("warn_two_in_half", "Ask before two in one half") { $0.warnTwoInHalf = $1 },
        .number("untouched_school_days", "A strand untouched for (school days)", 1...20) {
            $0.untouchedSchoolDays = $1
        },
        .flag("misses_ahead_on", "Lessons she'll miss goes first") { settings, isOn in
            if isOn { settings.leadRulesOff.remove(.missesAhead) } else { settings.leadRulesOff.insert(.missesAhead) }
        },
        .number("check_in_weeks", "Still need these? every (weeks, 0 never)", 0...26) { $0.checkInWeeks = $1 }
    ]

    static func upNextSettingsTool(context: @escaping MCPContextProvider) -> MCPToolDefinition {
        MCPToolDefinition(
            name: "up_next_settings",
            title: "Up Next Settings",
            description: "How Up next plans a day (Settings › Up next), and what the assistant may do about it. "
                + "action read (the default) says the basics and More rules in plain words with their "
                + "current values, and what the teacher allowed the assistant to do. action propose: ask for "
                + "one change to one setting (setting, value, and why); allowed only when the teacher chose "
                + "\"Also propose changes to More rules\", and it never applies anything: it waits for the "
                + "teacher's OK in Settings › Up next. Settings: "
                + proposableSettings.map(\.key).joined(separator: ", ") + ". Numbers are whole numbers; "
                + "child_limit_on, practice_first, use_prerequisites, one_per_half, second_other_subject, "
                + "warn_two_in_half and misses_ahead_on take true or false. action idea: leave a wish the "
                + "blocks of up_next_exceptions can't say (text); asking the same one again counts it. "
                + "Never write your own rules.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "action": ["type": "string", "enum": ["read", "propose", "idea"]],
                    "setting": [
                        "type": "string", "enum": .array(proposableSettings.map { .string($0.key) }),
                        "description": "For propose: the setting to change"
                    ],
                    "value": ["type": ["number", "boolean"], "description": "For propose: the new value"],
                    "why": ["type": "string", "description": "For propose: a few words of why"],
                    "text": ["type": "string", "description": "For idea: the wish, in a sentence"]
                ]
            ],
            annotations: .write,
            handler: { arguments in
                let modelContext = context()
                return try upNextSettings(
                    arguments, in: modelContext, base: .synced, permission: UpNextAssistant.permission,
                    store: .synced
                )
            }
        )
    }

    /// `base` is the key-value ledger, `permission` what the teacher allowed
    /// the assistant and `store` where the settings are kept: tests pass their own.
    static func upNextSettings(
        _ arguments: [String: JSONValue], in modelContext: NSManagedObjectContext,
        base: UpNextLedger, permission: UpNextAssistantPermission, store: UpNextSettingsStore.Backing,
        now: Date = Date()
    ) throws -> String {
        let ledger = base.forClass(of: modelContext).withRecords(in: modelContext)
        let action = arguments["action"]?.stringValue?.trimmed().lowercased() ?? "read"
        let reply: String
        switch action {
        case "read":
            return readSettings(ledger: ledger, permission: permission, store: store)
        case "propose":
            reply = try propose(arguments, ledger: ledger, permission: permission, store: store, now: now)
        case "idea":
            let text = try requireString(arguments, "text")
            guard let idea = ledger.addIdea(text, now: now) else {
                throw MCPToolError("Say the idea in a sentence.")
            }
            reply = idea.count == 1
                ? "Noted as an idea: \"\(idea.text)\". The teacher sees it in Settings › Up next."
                : "Noted again: \"\(idea.text)\". It has now been asked \(idea.count) times."
        default:
            throw MCPToolError("action is read, propose or idea.")
        }
        guard !modelContext.hasChanges || modelContext.safeSave() else {
            throw MCPToolError("The change could not be saved.")
        }
        return reply
    }

    private static func propose(
        _ arguments: [String: JSONValue], ledger: UpNextLedger, permission: UpNextAssistantPermission,
        store: UpNextSettingsStore.Backing, now: Date
    ) throws -> String {
        guard permission >= .proposeRules else {
            throw MCPToolError(
                "The teacher hasn't allowed the assistant to propose changes to How Up next plans. It can be allowed "
                    + "in Settings › Up next (AI assistant), or changed there directly. To leave a wish for the "
                    + "teacher instead, use action idea."
            )
        }
        let key = try requireString(arguments, "setting").lowercased()
        guard let setting = proposableSettings.first(where: { $0.key == key }) else {
            throw MCPToolError("setting is one of: " + proposableSettings.map(\.key).joined(separator: ", ") + ".")
        }
        var number = 0
        if let range = setting.range {
            guard let value = arguments["value"]?.intValue else {
                throw MCPToolError(
                    "\(setting.title) needs a whole number from \(range.lowerBound) to \(range.upperBound)."
                )
            }
            guard range.contains(value) else {
                throw MCPToolError(
                    "\(setting.title) goes from \(range.lowerBound) to \(range.upperBound), not \(value)."
                )
            }
            number = value
        } else {
            guard let value = arguments["value"]?.boolValue else {
                throw MCPToolError("\(setting.title) is on or off: pass value true or false.")
            }
            number = value ? 1 : 0
        }
        let standing = UpNextSettingsStore.standing(in: store)
        var proposed = standing
        setting.change(&proposed, number)
        proposed = proposed.clamped()
        let words = proposed.changes(from: standing)
        guard !words.isEmpty else { throw MCPToolError("That is already how it is, so there is nothing to propose.") }
        let why = arguments["why"]?.stringValue?.trimmed()
        ledger.saveProposal(UpNextRuleProposal(
            words: words, why: why?.isEmpty == false ? why : nil, settings: proposed, proposedAt: now
        ))
        return "Proposed: " + words.joined(separator: "; ")
            + ". It waits for the teacher's OK in Settings › Up next; nothing has changed yet."
    }

    // MARK: - Read

    private static func readSettings(
        ledger: UpNextLedger, permission: UpNextAssistantPermission, store: UpNextSettingsStore.Backing
    ) -> String {
        let settings = UpNextSettingsStore.standing(in: store)
        func onOff(_ value: Bool) -> String { value ? "on" : "off" }
        let leadOrder = settings.fullLeadOrder.map { rule -> String in
            let state = UpNextLeadRule.builtIn.contains(rule) ? "always on" : onOff(settings.isOn(rule))
            return "\(rule.title) (\(state))"
        }
        let modes = UpNextSubject.allCases.map { "\($0.title): \(settings.mode($0).title)" }
        let lines = [
            "The basics",
            "- Largest group: \(settings.largestGroup) children (a lesson marked Big group OK can be larger).",
            "- Lesson length: \(ledger.standardLength) minutes unless a lesson sets its own.",
            "- One lesson a child in each half of the day: \(onOff(settings.onePerHalf)).",
            "- How each subject is planned: " + modes.joined(separator: "; ") + ".",
            "- Who goes first, top first: " + leadOrder.joined(separator: ", ") + ".",
            "- No child goes more than \(settings.childLimitDays) school days without a lesson: "
                + onOff(settings.childLimitOn) + ".",
            "- No strand of hers waits more than \(settings.strandLimitWeeks) weeks (always on).",
            "More rules",
            "- Practice comes before the next lesson in a strand: \(onOff(settings.practiceFirst)); practice "
                + "untouched \(settings.practiceStaleDays) days asks \"Check she's ready\".",
            "- A lesson waits for the lessons it needs first (prerequisites): \(onOff(settings.usePrerequisites)).",
            "- Best group size from \(settings.bestGroupFrom) up to the largest.",
            "- Biology, Geography and History go as one big group when \(settings.bigGroupShare)% of the "
                + "children are due.",
            "- A lone child is held \(settings.waitForGroupDays) school days for others to catch up.",
            "- Half a group out: the group moves a day for missing children up to \(settings.postpones) times.",
            "- Not ready: the group waits \(settings.groupWaitsDays) days; a question is asked after "
                + "\(settings.notReadyFlag) times on one lesson.",
            "- A second lesson in a day only in another subject: \(onOff(settings.secondOtherSubject)).",
            "- Ask before the teacher's own plan gives a child two in one half: \(onOff(settings.warnTwoInHalf)).",
            "- A strand untouched for \(settings.untouchedSchoolDays) school days misses its weekly check.",
            "- Still need these? asks about special cases that stay every \(settings.checkInWeeks) weeks"
                + (settings.checkInWeeks == 0 ? " (never)." : "."),
            "The assistant: \(permission.title). \(permission.detail)"
        ]
        return lines.joined(separator: "\n")
    }
}
