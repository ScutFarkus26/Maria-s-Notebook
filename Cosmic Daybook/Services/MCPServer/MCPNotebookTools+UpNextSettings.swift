//
//  MCPNotebookTools+UpNextSettings.swift
//  Cosmic Daybook
//
//  `up_next_settings` (plan "Up next in three layers", step 7): Claude reads
//  the basics and More rules of Settings › Up next, proposes a change to one
//  of them (only when the teacher allowed it; the teacher OKs it in the app,
//  so it never applies a setting itself), or leaves an idea the blocks can't
//  say. Proposals and ideas are kept as records only (`UpNextLedger+Assistant`);
//  a proposal keeps only its one change, so OKing it never puts back any
//  other setting.
//

import CoreData
import Foundation

extension MCPNotebookTools {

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
                + UpNextRuleSetting.all.map(\.key).joined(separator: ", ") + ". Numbers are whole numbers; "
                + "child_limit_on, practice_first, use_prerequisites, one_per_half, second_other_subject, "
                + "warn_two_in_half and misses_ahead_on take true or false. action idea: leave a wish the "
                + "blocks of up_next_exceptions can't say (text); asking the same one again counts it. "
                + "Proposing the same change again doesn't add a second one. Never write your own rules.",
            inputSchema: [
                "type": "object",
                "properties": [
                    "action": ["type": "string", "enum": ["read", "propose", "idea"]],
                    "setting": [
                        "type": "string", "enum": .array(UpNextRuleSetting.all.map { .string($0.key) }),
                        "description": "For propose: the setting to change"
                    ],
                    "value": ["type": ["number", "boolean"], "description": "For propose: the new value"],
                    "why": ["type": "string", "description": "For propose: a few words of why"],
                    "text": ["type": "string", "description": "For idea: the wish, in a sentence"]
                ]
            ],
            annotations: .write,
            handler: { arguments in
                try undoingOnFailure(context()) { modelContext in
                    try upNextSettings(
                        arguments, in: modelContext, base: .synced, permission: UpNextAssistant.permission,
                        store: .synced
                    )
                }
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
            MCPCallOutcome.markNothingWritten()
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
        let key = try requireString(arguments, "setting")
        guard let setting = UpNextRuleSetting.named(key) else {
            throw MCPToolError("setting is one of: " + UpNextRuleSetting.all.map(\.key).joined(separator: ", ") + ".")
        }
        let number = try proposedValue(arguments, for: setting)
        let standing = UpNextSettingsStore.standing(in: store)
        var proposed = standing
        setting.change(&proposed, number)
        try checkGroupSizes(proposed, changing: setting)
        proposed = proposed.clamped()
        guard proposed != standing else {
            throw MCPToolError("That is already how it is, so there is nothing to propose.")
        }
        let value = setting.value(proposed)
        if let same = ledger.ruleProposals.first(where: { $0.setting == setting.key && $0.value == value }) {
            MCPCallOutcome.markNothingWritten()
            return "Already proposed: " + same.words.joined(separator: "; ") + " [id=\(same.id)]. It still waits "
                + "for the teacher's OK in Settings › Up next; nothing new was saved."
        }
        var words = proposed.changes(from: standing)
        if words.isEmpty {
            // A number whose rule is off (Days without a lesson while that
            // limit is off): the page's words leave it out, so say it here.
            words = [
                "\(setting.title) \(setting.value(standing)) → \(value) (it counts once its rule is turned on)"
            ]
        }
        let why = arguments["why"]?.stringValue?.trimmed()
        let proposal = UpNextRuleProposal(
            words: words, why: why?.isEmpty == false ? why : nil, setting: setting.key, value: value,
            proposedAt: now
        )
        ledger.saveProposal(proposal)
        return "Proposed: " + words.joined(separator: "; ") + " [id=\(proposal.id)]"
            + ". It waits for the teacher's OK in Settings › Up next; nothing has changed yet."
    }

    /// `value` as the setting takes it: a whole number in its range, or true or false.
    private static func proposedValue(_ arguments: [String: JSONValue], for setting: UpNextRuleSetting) throws -> Int {
        guard let range = setting.range else {
            guard let value = arguments["value"]?.boolValue else {
                throw MCPToolError("\(setting.title) is on or off: pass value true or false.")
            }
            return value ? 1 : 0
        }
        guard let value = arguments["value"]?.intValue else {
            throw MCPToolError("\(setting.title) needs a whole number from \(range.lowerBound) to \(range.upperBound).")
        }
        guard range.contains(value) else {
            throw MCPToolError("\(setting.title) goes from \(range.lowerBound) to \(range.upperBound), not \(value).")
        }
        return value
    }

    /// Best size from can't be more than the largest group (asked only of a
    /// change to either, so settings already crossed don't block another).
    private static func checkGroupSizes(_ proposed: UpNextSettings, changing setting: UpNextRuleSetting) throws {
        guard ["largest_group", "best_group_from"].contains(setting.key),
              proposed.bestGroupFrom > proposed.largestGroup else { return }
        if setting.key == "largest_group" {
            throw MCPToolError(
                "The largest group can't be smaller than Best size from, which is \(proposed.bestGroupFrom). "
                    + "Propose a smaller best_group_from first."
            )
        }
        throw MCPToolError(
            "Best size from can't be more than the largest group, which is \(proposed.largestGroup). "
                + "Propose a larger largest_group first."
        )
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
