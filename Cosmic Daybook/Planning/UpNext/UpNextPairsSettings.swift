//
//  UpNextPairsSettings.swift
//  Cosmic Daybook
//
//  Settings › Up next › Keep together / keep apart (pass 2, 2026-12-11):
//  Danny names two children and whether Up next keeps them in one group or
//  never puts them in one. Saved as Up next marks (`UpNextLedger+Pairs`).
//

import CoreData
import SwiftUI

struct UpNextPairsSettings: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator

    @State private var children: [(id: String, name: String)] = []
    @State private var pairs: [UpNextPair] = []
    @State private var one = ""
    @State private var other = ""
    @State private var kind = UpNextPair.Kind.apart
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Keep together or apart").font(.scaled(.subheadline, mac: 14, weight: .semibold))
            Text("Up next reads these when it forms groups. Two kept apart are never in one small group "
                + "(whole-class lessons and Biology, Geography and History take everyone); "
                + "two kept together go in the same group when a lesson is split.")
                .font(.scaled(.caption2, mac: 12)).foregroundStyle(.secondary)
            ForEach(pairs) { pair in
                HStack {
                    Text("\(name(pair.first)) and \(name(pair.second))").font(.callout)
                    Spacer()
                    Text(pair.kind.title).font(.scaled(.caption, mac: 12)).foregroundStyle(.secondary)
                    Button(role: .destructive) { set(pair, on: false) } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remove \(name(pair.first)) and \(name(pair.second))")
                }
            }
            HStack {
                childPicker("First child", selection: $one)
                childPicker("Second child", selection: $other)
                Picker("How", selection: $kind) {
                    ForEach(UpNextPair.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                Button("Add") { set(UpNextPair(kind, one, other), on: true) }
                    .disabled(one.isEmpty || other.isEmpty || one == other)
            }
            if failed {
                Text("Couldn't save the change. Try again.").font(.scaled(.caption, mac: 12)).foregroundStyle(.red)
            }
        }
        .onAppear(perform: load)
    }

    private func childPicker(_ title: String, selection: Binding<String>) -> some View {
        Picker(title, selection: selection) {
            Text("Choose").tag("")
            ForEach(children, id: \.id) { Text($0.name).tag($0.id) }
        }
        .labelsHidden()
    }

    private func name(_ id: String) -> String {
        children.first { $0.id.uppercased() == id.uppercased() }?.name ?? "A child"
    }

    private var ledger: UpNextLedger { UpNextLedger.synced.forClass(of: viewContext).withRecords(in: viewContext) }

    private func load() {
        children = DataQueryService(context: viewContext).fetchAllStudents(excludeWithdrawn: true)
            .compactMap { student in student.id.map { ($0.uuidString, student.shortName) } }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        pairs = ledger.pairs
    }

    private func set(_ pair: UpNextPair, on: Bool) {
        ledger.setPair(pair, on: on)
        failed = viewContext.hasChanges && !saveCoordinator.save(viewContext, reason: "Keep together or apart")
        pairs = ledger.pairs
        if on { one = ""; other = "" }
    }
}
