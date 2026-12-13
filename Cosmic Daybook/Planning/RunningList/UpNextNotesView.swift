//
//  UpNextNotesView.swift
//  Cosmic Daybook
//
//  Danny's notes for Claude, in full (plan "Up next running list", steps 4
//  and 5): on the Up next page and in Settings › Up next. He adds them by
//  talking to Claude in chat (MCP `notes_for_claude`); here he reads them
//  and deletes one when it's done. Claude reorders the list right after a
//  note and each morning. Needed-first work that isn't done by its due
//  day shows above them, with a later day for the lesson (`NeededFirstWatch`).
//

import CoreData
import SwiftUI

struct UpNextNotesView: View {
    /// Shows Delete on each note (Settings); the Up next page only reads.
    var canDelete = true

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator
    @Environment(\.isSampleClassroom) private var isSampleClassroom
    @State private var notes: [UpNextNote] = []
    /// Needed-first work not done by its due day (plan "Giving a lesson", step 5).
    @State private var late: [NeededFirstLate] = []

    private var ledger: UpNextLedger {
        (isSampleClassroom ? UpNextLedger.sampleClass : .synced).withRecords(in: viewContext)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(late) { item in
                Label(item.line, systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !late.isEmpty { Divider() }
            if notes.isEmpty {
                Text("No notes yet. Tell Claude in chat, for example \"Dalia finishes her Geometry strand "
                    + "in two weeks\".")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(notes) { note in
                UpNextNoteRow(note: note, today: Date()) {
                    if canDelete {
                        Button("Delete", role: .destructive) { delete(note) }
                            .controlSize(.small)
                    }
                }
                if note.id != notes.last?.id { Divider() }
            }
        }
        .onAppear {
            load()
            // Read once when shown, not on every change: it reads the lesson order.
            late = isSampleClassroom ? [] : NeededFirstWatch.late(in: viewContext)
        }
        .onReceive(NotificationCenter.default.publisher(
            for: .NSManagedObjectContextObjectsDidChange, object: viewContext
        )) { _ in
            load()
        }
    }

    private func load() {
        let read = ledger.notesForClaude
        if read != notes { notes = read }
    }

    private func delete(_ note: UpNextNote) {
        ledger.removeNote(id: note.id)
        saveCoordinator.save(viewContext, reason: "Delete a note for Claude")
        load()
    }
}

/// One note: its words in full, when it was added and when it ends.
struct UpNextNoteRow<Trailing: View>: View {
    let note: UpNextNote
    let today: Date
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(note.text)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Text(UpNextNoteWords.detail(note, today: today))
                    .font(.scaled(.caption, mac: 12)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            trailing()
        }
    }
}

enum UpNextNoteWords {
    /// "Added Dec 10 · ends Dec 24", "Added Dec 10 · ended Dec 24".
    static func detail(_ note: UpNextNote, today: Date) -> String {
        var parts = ["Added \(note.added.formatted(.dateTime.month(.abbreviated).day()))"]
        if let ends = note.ends {
            let day = ends.formatted(.dateTime.month(.abbreviated).day())
            let ended = note.hasEnded(by: AppCalendar.shared.startOfDay(for: today))
            parts.append(ended ? "ended \(day)" : "ends \(day)")
        }
        return parts.joined(separator: " · ")
    }
}
