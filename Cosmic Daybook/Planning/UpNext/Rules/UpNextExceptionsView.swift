//
//  UpNextExceptionsView.swift
//  Cosmic Daybook
//
//  Settings › Up next › 3 Special cases (plan "Up next in three layers",
//  step 6, which renamed the Exceptions of plan "Up next rules in Settings";
//  mockups "Blocks" and "Ends"): the special cases that beat More rules
//  until they end, in four lists (not available, who works together,
//  subjects and order, allowances) and the ones ended in the last 30 days,
//  with the type-or-say box on top and a builder for the rest. Keep-together
//  pairs saved before Exceptions still count and are listed with who works
//  together. Code names keep "exception", as the saved marks do.
//

import CoreData
import SwiftUI

struct UpNextExceptionsView: View {
    /// Moves when the assistant part adds one, so the lists read again.
    var reloadToken = 0

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator
    @AppStorage(UpNextSpecialCaseLink.pendingKey) private var pending = ""

    @State private var roster: [UpNextExceptionChild] = []
    @State private var exceptions: [UpNextException] = []
    @State private var pairs: [UpNextPair] = []
    @State private var editing: UpNextException?
    @State private var failed = false
    /// The special case a Why line asked for, taken from `pending`.
    @State private var request: String?
    /// The row a Why line opened, outlined for a moment.
    @State private var highlighted: String?

    private var ledger: UpNextLedger { UpNextLedger.synced.forClass(of: viewContext).withRecords(in: viewContext) }
    private var today: Date { AppCalendar.shared.startOfDay(for: Date()) }

    var body: some View {
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 14) {
                UpNextExceptionSayBox(roster: roster) { editing = $0 }
                Button("Add a special case…", systemImage: "plus") {
                    editing = UpNextException(kind: .unavailable, children: [])
                }
                .buttonStyle(.bordered)
                section("Not available", items: running.filter { $0.kind == .unavailable })
                togetherSection
                section("Subjects and order", items: running.filter { Self.subjectKinds.contains($0.kind) })
                section("Allowances", items: running.filter { $0.kind == .twoInHalf })
                endedSection
                if failed {
                    Text("Couldn't save the change. Try again.").font(.callout).foregroundStyle(.red)
                }
            }
            .onChange(of: pending, initial: true) { _, id in
                guard !id.isEmpty else { return }
                request = id
                pending = ""
            }
            .task(id: request) { await show(request, with: proxy) }
        }
        .onAppear(perform: load)
        .onChange(of: reloadToken) { _, _ in load() }
        .sheet(item: $editing) { draft in
            UpNextExceptionBuilder(
                exception: draft, roster: roster, isNew: !exceptions.contains { $0.id == draft.id }
            ) { saved in
                save(saved)
                editing = nil
            } cancel: {
                editing = nil
            }
        }
    }

    private static let subjectKinds: Set<UpNextException.Kind> = [
        .pauseSubject, .moveUp, .moveDown, .onlyIn, .notOn, .atMostPerWeek
    ]

    private var running: [UpNextException] {
        exceptions.filter { !$0.hasEnded(before: today, calendar: AppCalendar.shared) }
    }

    /// Loser id → the newer one that overrules it, among the running ones.
    private var overruled: [String: String] { UpNextException.overruled(running) }

    // MARK: Lists

    private func section(_ title: String, items: [UpNextException]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold))
            if items.isEmpty {
                Text("None.").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(items) { row($0) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var togetherSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Who works together").font(.subheadline.weight(.semibold))
            let items = running.filter(\.kind.isPair)
            if items.isEmpty && pairs.isEmpty {
                Text("None.").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(items) { row($0) }
            ForEach(pairs) { pair in
                HStack {
                    Text("\(name(pair.first)) and \(name(pair.second)) "
                        + (pair.kind == .apart ? "are never in the same group" : "go together when they can")
                        + ", until removed.")
                        .font(.callout)
                    Spacer()
                    Button("Remove", role: .destructive) { removePair(pair) }
                        .buttonStyle(.borderless)
                        .upNextHitTarget()
                }
                .padding(10)
                .background(Garden.paper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var endedSection: some View {
        let ended = exceptions.filter {
            $0.hasEnded(before: today, calendar: AppCalendar.shared)
                && !$0.isLetGo(on: today, calendar: AppCalendar.shared)
        }
        if !ended.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Ended").font(.subheadline.weight(.semibold))
                Text("Kept here for 30 days.").font(.caption).foregroundStyle(.secondary)
                ForEach(ended) { exception in
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            endedWords(exception)
                            Spacer()
                            turnBackOnButton(exception)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            endedWords(exception)
                            turnBackOnButton(exception)
                        }
                    }
                    .id(UpNextSpecialCaseLink.anchor(exception.id))
                }
            }
        }
    }

    /// The sentence, which ends with why it ended ("Ruth caught up Jan 6").
    private func endedWords(_ exception: UpNextException) -> some View {
        Text(exception.sentence(names: name, today: today))
            .font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func turnBackOnButton(_ exception: UpNextException) -> some View {
        Button("Turn back on") { turnBackOn(exception) }
            .buttonStyle(.borderless)
            .upNextHitTarget()
    }

    private func row(_ exception: UpNextException) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text(exception.sentence(names: name, today: today))
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                if exception.isFromAssistant {
                    Text("Assistant")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Garden.accent.opacity(0.14), in: Capsule())
                        .foregroundStyle(Garden.accent)
                }
                if let winner = winner(over: exception) {
                    Text("Overruled by the newer: " + winner.sentence(names: name, today: today))
                        .font(.caption).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 6)
            if canUndo(exception) {
                Button("Undo") { remove(exception) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityLabel("Undo what the assistant added")
            }
            Menu {
                Button("Change…") { editing = exception }
                Button("Turn off") { turnOff(exception) }
                Button("Delete", role: .destructive) { remove(exception) }
            } label: {
                Image(systemName: "ellipsis.circle").upNextHitTarget()
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel("Change or turn off")
            .help("Change, turn off or delete")
        }
        .padding(10)
        .background(Garden.paper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Garden.accent, lineWidth: 2)
                .opacity(highlighted == exception.id ? 1 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        )
        .id(UpNextSpecialCaseLink.anchor(exception.id))
    }

    // MARK: Changes

    private func name(_ id: String) -> String {
        roster.first { $0.id.caseInsensitiveCompare(id) == .orderedSame }?.name ?? "A child"
    }

    private func load() {
        roster = UpNextExceptionChild.roster(in: viewContext)
        let ledger = ledger
        ledger.letGoOfOldExceptions(today: today)
        exceptions = ledger.exceptions
        pairs = ledger.pairs
        saveIfNeeded()
    }

    private func save(_ exception: UpNextException) {
        var exception = exception
        // A new one is the newest: it wins a clash (`overruled`).
        if exception.addedAt == nil { exception.addedAt = Date() }
        ledger.saveException(exception)
        saveIfNeeded()
        load()
    }

    private func turnOff(_ exception: UpNextException) {
        var copy = exception
        let yesterday = AppCalendar.shared.date(byAdding: .day, value: -1, to: today) ?? today
        copy.endedOn = UpNextLedger.dayString(yesterday)
        save(copy)
    }

    /// On again; one whose day has passed opens the builder to say when.
    private func turnBackOn(_ exception: UpNextException) {
        // On again counts as kept today, so "Still need these?" doesn't ask at once.
        let kept = UpNextLedger.dayString(today)
        if var back = exception.turnedBackOn(today: today) {
            back.keptOn = kept
            save(back)
        } else {
            var draft = exception
            draft.endedOn = nil
            draft.endedReason = nil
            draft.endsWhen = nil
            draft.lessonID = nil
            draft.workID = nil
            draft.keptOn = kept
            draft.span = .oneDay
            draft.day = nil
            draft.until = nil
            editing = draft
        }
    }

    private func remove(_ exception: UpNextException) {
        ledger.removeException(id: exception.id)
        saveIfNeeded()
        load()
    }

    private func removePair(_ pair: UpNextPair) {
        ledger.setPair(pair, on: false)
        saveIfNeeded()
        load()
    }

    private func saveIfNeeded() {
        failed = viewContext.hasChanges && !saveCoordinator.save(viewContext, reason: "Up next special case")
    }
}

// MARK: - Clashes, Undo, and opening from a Why line

extension UpNextExceptionsView {
    /// The newer special case that overrules this one, if any.
    private func winner(over exception: UpNextException) -> UpNextException? {
        guard let id = overruled[exception.id] else { return nil }
        return exceptions.first { $0.id == id }
    }

    /// The assistant added it today, and may add them: Undo takes it away.
    private func canUndo(_ exception: UpNextException) -> Bool {
        guard exception.isFromAssistant, UpNextAssistant.permission >= .addSpecialCases,
              let added = exception.addedAt else { return false }
        return AppCalendar.shared.isDate(added, inSameDayAs: today)
    }

    // MARK: Opened from a Why line

    /// Scrolls to the special case a Why line opened, outlines it, and lets
    /// the request go.
    private func show(_ id: String?, with proxy: ScrollViewProxy) async {
        guard let id else { return }
        if exceptions.isEmpty { load() }
        // The page settles first, as a search jump does.
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        guard exceptions.contains(where: { $0.id == id }) else {
            request = nil
            return
        }
        adaptiveWithAnimation(.easeInOut(duration: 0.35)) {
            proxy.scrollTo(UpNextSpecialCaseLink.anchor(id), anchor: .center)
        }
        highlighted = id
        try? await Task.sleep(for: .seconds(1.5))
        adaptiveWithAnimation(.easeOut(duration: 0.6)) { highlighted = nil }
        request = nil
    }
}

/// A child on the roster, for the special-case builder and the box.
struct UpNextExceptionChild: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    /// First name, last name and nickname, for matching what Danny typed.
    let words: [String]

    @MainActor
    static func roster(in context: NSManagedObjectContext) -> [UpNextExceptionChild] {
        DataQueryService(context: context).fetchAllStudents(excludeWithdrawn: true)
            .compactMap { student in
                student.id.map {
                    UpNextExceptionChild(
                        id: $0.uuidString, name: student.shortName,
                        words: [student.firstName, student.lastName, student.nickname ?? ""].filter { !$0.isEmpty }
                    )
                }
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
