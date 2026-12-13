//
//  UpNextExceptionsView.swift
//  Cosmic Daybook
//
//  Settings › Up next › Exceptions (plan "Up next rules in Settings", step 3;
//  mockups "MacExceptions" and "MiniExceptions"): the special cases that beat
//  Up next's rules, in four lists (not available, who works together,
//  allowances, ended in the last 30 days), with the type-or-say box on top
//  and a builder for the rest. Replaces Keep together or apart: the pairs
//  saved there still count and are listed with who works together.
//

import CoreData
import SwiftUI

struct UpNextExceptionsView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator

    @State private var roster: [UpNextExceptionChild] = []
    @State private var exceptions: [UpNextException] = []
    @State private var pairs: [UpNextPair] = []
    @State private var editing: UpNextException?
    @State private var failed = false

    private var ledger: UpNextLedger { UpNextLedger.synced.forClass(of: viewContext).withRecords(in: viewContext) }
    private var today: Date { AppCalendar.shared.startOfDay(for: Date()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            UpNextExceptionSayBox(roster: roster) { editing = $0 }
            HStack {
                Text("Special cases beat Up next's rules until they end.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Button("Add an exception", systemImage: "plus") {
                    editing = UpNextException(kind: .unavailable, children: [])
                }
                .buttonStyle(.bordered)
            }
            section("Not available", items: running.filter { $0.kind == .unavailable })
            togetherSection
            section("Allowances", items: running.filter { $0.kind == .twoInHalf || $0.kind == .pauseSubject })
            endedSection
            if failed {
                Text("Couldn't save the change. Try again.").font(.callout).foregroundStyle(.red)
            }
        }
        .onAppear(perform: load)
        .sheet(item: $editing) { draft in
            UpNextExceptionBuilder(exception: draft, roster: roster) { saved in
                save(saved)
                editing = nil
            } cancel: {
                editing = nil
            }
        }
    }

    private var running: [UpNextException] {
        exceptions.filter { !$0.hasEnded(before: today, calendar: AppCalendar.shared) }
    }

    // MARK: Lists

    private func section(_ title: String, items: [UpNextException]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            if items.isEmpty {
                Text("None.").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(items) { row($0) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var togetherSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Who works together").font(.headline)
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
                }
                .padding(10)
                .background(Garden.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
                Text("Ended").font(.headline)
                Text("Kept here for 30 days.").font(.caption).foregroundStyle(.secondary)
                ForEach(ended) { exception in
                    HStack {
                        Text(exception.sentence(names: name, today: today)).font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button("Turn back on") { turnBackOn(exception) }
                            .buttonStyle(.borderless)
                    }
                }
            }
        }
    }

    private func row(_ exception: UpNextException) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(exception.sentence(names: name, today: today)).font(.callout)
                if exception.fromNote {
                    Text("from your note").font(.caption.weight(.semibold)).foregroundStyle(Garden.accent)
                }
            }
            Spacer()
            Menu {
                Button("Change…") { editing = exception }
                Button("Turn off") { turnOff(exception) }
                Button("Delete", role: .destructive) { remove(exception) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel("Change or turn off")
            .help("Change, turn off or delete")
        }
        .padding(10)
        .background(Garden.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
        if let back = exception.turnedBackOn(today: today) {
            save(back)
        } else {
            var draft = exception
            draft.endedOn = nil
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
        failed = viewContext.hasChanges && !saveCoordinator.save(viewContext, reason: "Up next exception")
    }
}

/// A child on the roster, for the exception builder and the box.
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
