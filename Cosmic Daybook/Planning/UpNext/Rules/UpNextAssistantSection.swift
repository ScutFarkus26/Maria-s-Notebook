//
//  UpNextAssistantSection.swift
//  Cosmic Daybook
//
//  Settings › Up next › + AI assistant (plan "Up next in three layers",
//  step 6), shown only while an assistant is connected through the app's
//  connector: what it may do (one choice), its suggested special cases
//  (Add it / No thanks), its proposed changes to More rules (Look at it puts
//  that one change into the page's draft, keeping the rest of the draft, so
//  What you changed and When should this start confirm it as any change; it
//  goes once that change is in effect),
//  and its ideas, the wishes the blocks can't say yet. All of it is kept as
//  records only (`UpNextLedger+Assistant`), so it never plans a day.
//

import Combine
import CoreData
import SwiftUI

struct UpNextAssistantSection: View {
    /// The page's draft of the basics and More rules.
    let model: UpNextRulesModel
    /// A suggestion became a special case: the list reads again.
    let changed: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator
    @State private var permission = UpNextAssistantPermission.onlySuggest
    @State private var suggestions: [UpNextException] = []
    @State private var proposals: [UpNextRuleProposal] = []
    @State private var ideas: [UpNextIdea] = []
    @State private var roster: [UpNextExceptionChild] = []
    @State private var failed = false
    /// The proposal put into the draft, and the apply count then.
    @State private var lookingAt: (id: String, count: Int)?

    private var ledger: UpNextLedger { UpNextLedger.synced.forClass(of: viewContext).withRecords(in: viewContext) }
    private var today: Date { AppCalendar.shared.startOfDay(for: Date()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Connected through the app's connector", systemImage: "link")
                .font(.callout).foregroundStyle(.secondary)
            permissionPicker
            Divider()
            suggestionList
            Divider()
            proposalList
            Divider()
            ideaList
            if failed {
                Text("Couldn't save the change. Try again.").font(.callout).foregroundStyle(.red)
            }
        }
        .onAppear(perform: load)
        .onReceive(NotificationCenter.default.publisher(for: UpNextLedger.didWrite)) { _ in load() }
        // A suggestion, idea or proposal made on another device (the Mac the
        // assistant talks to) arrives as the import's save of its marks.
        .onReceive(Self.markSaves()) { _ in load() }
        .onReceive(NotificationCenter.default.publisher(for: .syncedPreferencesDidChange)) { _ in
            permission = UpNextAssistant.permission
        }
        .onChange(of: model.appliedCount) { _, _ in
            // The proposal's change is in effect: it has done its job.
            guard let looked = lookingAt else { return }
            lookingAt = nil
            ledger.removeProposal(id: looked.id)
            saveAndLoad()
        }
        .onChange(of: model.hasChanges) { _, hasChanges in
            // Forgotten rather than put into effect: the proposal stays.
            if !hasChanges, let looked = lookingAt, looked.count == model.appliedCount { lookingAt = nil }
        }
    }

    // MARK: - What it may do

    private var permissionPicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Outside a Form, an iPhone or iPad menu picker shows only its value: the label is drawn here.
            LabeledContent("The assistant may") {
                picker.labelsHidden()
            }
            Text(permission.detail).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var picker: some View {
        Picker("The assistant may", selection: Binding(
            get: { permission },
            set: { new in
                permission = new
                UpNextAssistant.setPermission(new)
            }
        )) {
            ForEach(UpNextAssistantPermission.allCases, id: \.self) { choice in
                Text(choice == .addSpecialCases ? "Add special cases (you can undo)" : choice.title).tag(choice)
            }
        }
    }

    // MARK: - Suggestions

    private var suggestionList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Suggestions").font(.subheadline.weight(.semibold))
            if suggestions.isEmpty {
                Text("None waiting.").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(suggestions) { suggestion in
                card {
                    Text(sentence(suggestion)).font(.callout).fixedSize(horizontal: false, vertical: true)
                    if let note = suggestion.note {
                        Text("Why: " + note).font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button { accept(suggestion) } label: { choiceLabel("Add it") }
                            .buttonStyle(.borderedProminent)
                            .disabled(!suggestion.isComplete)
                        Button { decline(suggestion) } label: { choiceLabel("No thanks") }
                            .buttonStyle(.bordered)
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    /// The sentence without the note, which shows as Why.
    private func sentence(_ exception: UpNextException) -> String {
        var shown = exception
        shown.note = nil
        return shown.sentence(names: name, today: today)
    }

    // MARK: - Proposed rule changes

    private var proposalList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Proposed changes to More rules").font(.subheadline.weight(.semibold))
            if proposals.isEmpty {
                Text("None waiting.").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(proposals) { proposal in
                card {
                    ForEach(proposal.words, id: \.self) { Label($0, systemImage: "pencil").font(.callout) }
                    if let why = proposal.why {
                        Text("Why: " + why).font(.caption).foregroundStyle(.secondary)
                    }
                    if lookingAt?.id == proposal.id {
                        Text("It's in What you changed, under More rules. Choose when it starts there, or forget it.")
                            .font(.caption).foregroundStyle(Garden.accent)
                    } else if proposal.ruleSetting == nil || proposal.value == nil {
                        // Saved by an earlier version as a whole set of settings:
                        // which of them was the change can't be told, so it can't
                        // go into the draft without undoing other changes.
                        Text("This one was made by an earlier version and can't be looked at here. "
                            + "Ask the assistant again if you still want it.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button { decline(proposal) } label: { choiceLabel("Remove") }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    } else {
                        HStack {
                            Button { look(at: proposal) } label: { choiceLabel("Look at it") }
                                .buttonStyle(.borderedProminent)
                            Button { decline(proposal) } label: { choiceLabel("No thanks") }
                                .buttonStyle(.bordered)
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    // MARK: - Ideas

    private var ideaList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ideas").font(.subheadline.weight(.semibold))
            Text("Things you asked for that the special cases and rules can't say yet.")
                .font(.caption).foregroundStyle(.secondary)
            if ideas.isEmpty {
                Text("None yet.").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(ideas) { idea in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(idea.text).font(.callout).fixedSize(horizontal: false, vertical: true)
                        Text(idea.count == 1 ? "asked once" : "asked \(idea.count) times")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 6)
                    Button { dismiss(idea) } label: {
                        Image(systemName: "xmark.circle").upNextHitTarget()
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Dismiss this idea")
                    .help("Dismiss")
                }
            }
        }
    }

    /// A choice's words with a 44-point target to tap on iPhone and iPad (`upNextHitTarget`).
    private func choiceLabel(_ title: String) -> some View {
        Text(title).upNextHitTarget()
    }

    /// Saves of Up next's marks on any context, the import's among them, on the main run loop.
    nonisolated static func markSaves() -> some Publisher<Void, Never> {
        NotificationCenter.default.publisher(for: .NSManagedObjectContextDidSave)
            // @Sendable: runs on the saving context's queue.
            .filter { @Sendable note in ManagedObjectChangeScope.saveTouches(["UpNextMark"], in: note.userInfo) }
            .map { @Sendable _ in () }
            .receive(on: RunLoop.main)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6, content: content)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Garden.paper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Changes

    private func name(_ id: String) -> String {
        roster.first { $0.id.caseInsensitiveCompare(id) == .orderedSame }?.name ?? "A child"
    }

    private func load() {
        roster = UpNextExceptionChild.roster(in: viewContext)
        permission = UpNextAssistant.permission
        let ledger = ledger
        suggestions = ledger.suggestedExceptions
        proposals = ledger.ruleProposals
        ideas = ledger.ideas
        // A proposal taken away elsewhere is no longer being looked at.
        if let looked = lookingAt, !proposals.contains(where: { $0.id == looked.id }) { lookingAt = nil }
    }

    private func accept(_ suggestion: UpNextException) {
        ledger.acceptSuggestion(id: suggestion.id)
        saveAndLoad()
        changed()
    }

    private func decline(_ suggestion: UpNextException) {
        ledger.removeSuggestion(id: suggestion.id)
        saveAndLoad()
    }

    /// Its one change into the draft, on top of whatever else the draft
    /// holds; Try it's result, which was for the draft before, goes.
    private func look(at proposal: UpNextRuleProposal) {
        guard let changed = proposal.applied(to: model.draft)?.clamped(),
              proposal.applied(to: model.saved)?.clamped() != model.saved else {
            // Already how it plans (or not readable): nothing to look at.
            decline(proposal)
            return
        }
        model.discardDraft()
        model.draft = changed
        lookingAt = (proposal.id, model.appliedCount)
    }

    private func decline(_ proposal: UpNextRuleProposal) {
        if lookingAt?.id == proposal.id { lookingAt = nil }
        ledger.removeProposal(id: proposal.id)
        saveAndLoad()
    }

    private func dismiss(_ idea: UpNextIdea) {
        ledger.dismissIdea(id: idea.id)
        saveAndLoad()
    }

    private func saveAndLoad() {
        failed = viewContext.hasChanges && !saveCoordinator.save(viewContext, reason: "Up next assistant")
        load()
    }
}
