//
//  UpNextLedger+Assistant.swift
//  Cosmic Daybook
//
//  What an AI assistant leaves for the teacher (plan "Up next in three
//  layers", steps 2 and 6): suggested special cases, ideas the blocks can't
//  say, and proposed changes to How it plans. Each is kept as Up next marks
//  under its own key, as records only (`recordsOnlyKeys`), never in
//  `UpNext.exceptions`: an older build never sees them, so a suggestion can
//  never plan a day. Nothing here changes the plan until the teacher says yes.
//

import Foundation

/// An idea the assistant couldn't build from the blocks: a wish to make a
/// real rule of later. Asked again, its count goes up.
nonisolated struct UpNextIdea: Sendable, Hashable, Codable, Identifiable {
    var id: String = UUID().uuidString
    var text: String
    var count = 1
    var lastAsked: Date?
}

/// A change to How it plans the assistant proposed: the whole settings it
/// would make, and the words for it. The teacher OKs it in the app, where it
/// goes into the draft and "When should this start?" as any change does.
nonisolated struct UpNextRuleProposal: Sendable, Equatable, Codable, Identifiable {
    var id: String = UUID().uuidString
    /// "Largest group 5 → 4".
    var words: [String]
    var why: String?
    var settings: UpNextSettings
    var proposedAt: Date?
}

extension UpNextLedger {

    nonisolated static let suggestedExceptionsKey = keyPrefix + "suggestedExceptions"
    nonisolated static let ideasKey = keyPrefix + "ideas"
    nonisolated static let proposalsKey = keyPrefix + "proposals"

    // MARK: Suggested special cases

    /// Suggestions waiting for Add it / No thanks, oldest first.
    var suggestedExceptions: [UpNextException] {
        read(Self.suggestedExceptionsKey).compactMap(Self.exception(from:))
    }

    func saveSuggestion(_ exception: UpNextException) {
        replace(Self.suggestedExceptionsKey, id: exception.id, with: Self.entry(exception))
    }

    func removeSuggestion(id: String) {
        replace(Self.suggestedExceptionsKey, id: id, with: nil)
    }

    /// Add it: the suggestion becomes a special case from now (it keeps the
    /// assistant's mark), and leaves the suggestions. Returns it.
    @discardableResult
    func acceptSuggestion(id: String, now: Date = Date()) -> UpNextException? {
        guard var exception = suggestedExceptions.first(where: { $0.id == id }) else { return nil }
        exception.addedAt = now
        exception.fromNote = true
        saveException(exception)
        removeSuggestion(id: id)
        return exception
    }

    // MARK: Ideas

    /// Ideas, most asked first.
    var ideas: [UpNextIdea] {
        read(Self.ideasKey).compactMap { Self.decode(UpNextIdea.self, $0) }
            .sorted { ($0.count, $0.lastAsked ?? .distantPast) > ($1.count, $1.lastAsked ?? .distantPast) }
    }

    /// Adds an idea, or counts one more ask of the same words. Returns it.
    @discardableResult
    func addIdea(_ text: String, now: Date = Date()) -> UpNextIdea? {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return nil }
        var idea = ideas.first { $0.text.caseInsensitiveCompare(words) == .orderedSame }
            ?? UpNextIdea(text: words, count: 0)
        idea.count += 1
        idea.lastAsked = now
        replace(Self.ideasKey, id: idea.id, with: Self.encode(idea))
        return idea
    }

    func dismissIdea(id: String) {
        replace(Self.ideasKey, id: id, with: nil)
    }

    // MARK: Proposed rule changes

    var ruleProposals: [UpNextRuleProposal] {
        read(Self.proposalsKey).compactMap { Self.decode(UpNextRuleProposal.self, $0) }
    }

    func saveProposal(_ proposal: UpNextRuleProposal) {
        replace(Self.proposalsKey, id: proposal.id, with: Self.encode(proposal))
    }

    func removeProposal(id: String) {
        replace(Self.proposalsKey, id: id, with: nil)
    }

    // MARK: Entries

    /// The entries under `key` with the one whose id is `id` replaced by
    /// `entry` (nil takes it out). An entry this build can't read is kept.
    private func replace(_ key: String, id: String, with entry: String?) {
        let entries = read(key)
        var kept = entries.filter { Self.entryID($0) != id }
        if let entry { kept.append(entry) }
        if kept != entries { write(key, kept.isEmpty ? nil : kept) }
    }

    nonisolated private struct EntryID: Decodable { let id: String }

    nonisolated private static func entryID(_ entry: String) -> String? {
        decode(EntryID.self, entry)?.id
    }

    nonisolated private static func decode<T: Decodable>(_ type: T.Type, _ entry: String) -> T? {
        try? JSONDecoder().decode(type, from: Data(entry.utf8))
    }

    nonisolated private static func encode(_ value: some Encodable) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(value)).flatMap { String(data: $0, encoding: .utf8) }
    }
}

/// What the assistant may do (Settings › Up next › AI assistant): one choice,
/// kept in iCloud key-value storage so every device answers the same.
nonisolated enum UpNextAssistantPermission: String, Sendable, CaseIterable, Comparable {
    /// Suggestions wait for Add it here, or a yes in the chat. The standard.
    case onlySuggest
    /// It adds special cases (Undo on the page).
    case addSpecialCases
    /// And proposes changes to More rules, always OK'd in the app.
    case proposeRules

    var title: String {
        switch self {
        case .onlySuggest: "Only suggest"
        case .addSpecialCases: "Add special cases"
        case .proposeRules: "Also propose changes to More rules"
        }
    }

    var detail: String {
        switch self {
        case .onlySuggest: "You add each one here, or say yes in the chat."
        case .addSpecialCases: "It adds them; you can undo or end any here."
        case .proposeRules: "Rule changes still wait for your OK here."
        }
    }

    private var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }

    static let key = UpNextLedger.keyPrefix + "assistantPermission"
    /// Set by the Mac while "Allow Claude Desktop Access" is on, so every
    /// device knows an assistant is connected.
    static let connectedKey = UpNextLedger.keyPrefix + "assistantConnected"
}

enum UpNextAssistant {
    static var permission: UpNextAssistantPermission {
        (SyncedPreferencesStore.shared.get(key: UpNextAssistantPermission.key) as? String)
            .flatMap(UpNextAssistantPermission.init(rawValue:)) ?? .onlySuggest
    }

    static func setPermission(_ permission: UpNextAssistantPermission) {
        SyncedPreferencesStore.shared.set(permission.rawValue, forKey: UpNextAssistantPermission.key)
    }

    /// Whether an assistant is connected through the app's connector: this
    /// Mac's own switch, or the one the Mac shares with the other devices.
    static var isConnected: Bool {
        if UserDefaults.standard.bool(forKey: UserDefaultsKeys.aiMCPServerEnabled) { return true }
        return SyncedPreferencesStore.shared.get(key: UpNextAssistantPermission.connectedKey) as? Bool ?? false
    }

    /// The Mac shares its switch (`MCPServerService.applySettings`).
    static func shareConnected(_ isOn: Bool) {
        let store = SyncedPreferencesStore.shared
        if store.get(key: UpNextAssistantPermission.connectedKey) as? Bool != isOn {
            store.set(isOn, forKey: UpNextAssistantPermission.connectedKey)
        }
    }
}
