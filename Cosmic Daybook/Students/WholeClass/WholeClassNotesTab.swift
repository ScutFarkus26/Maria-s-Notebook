// WholeClassNotesTab.swift
// Students › Whole class › Notes (slim sidebar, 2026-12-12): the notes about
// the whole class or a group (All / Whole class / Groups), and beside them
// what is coming up on the school calendar, with Add an event. Notes about
// one child stay on her page. "Add a note" is in the page's toolbar.

import CoreData
import Combine
import SwiftUI

struct WholeClassNotesTab: View {
    /// Which class notes show.
    enum Filter: String, CaseIterable, Identifiable {
        case all, wholeClass, groups
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: "All"
            case .wholeClass: "Whole class"
            case .groups: "Groups"
            }
        }
    }

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dependencies) private var dependencies
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif
    @State private var filter: Filter = .all
    @State private var notes: [UnifiedObservationItem] = []
    @State private var events: [WholeClassEvents.Event] = []
    @State private var isAddingEvent = false
    @State private var noteBeingEdited: CDNote?

    private var shownNotes: [UnifiedObservationItem] {
        switch filter {
        case .all: notes
        case .wholeClass: notes.filter { $0.studentIDs.isEmpty }
        case .groups: notes.filter { $0.studentIDs.count > 1 }
        }
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 20) {
                notesColumn.frame(minWidth: 420, maxWidth: .infinity)
                comingUpColumn.frame(width: 300)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    comingUpColumn
                    notesList(scrolls: false)
                }
                .padding(16)
            }
        }
        .padding(.top, 12)
        .task { reload() }
        .onReceive(NotificationCenter.default.publisher(for: .noteDidSave)) { _ in reload() }
        .onReceive(NotificationCenter.default.publisher(for: .NSManagedObjectContextDidSave).receive(on: RunLoop.main)) { note in
            guard WholeClassEvents.touchesDayPads(note.userInfo) else { return }
            events = WholeClassEvents.comingUp(in: viewContext)
        }
        .sheet(isPresented: $isAddingEvent) {
            AddEventSheet { events = WholeClassEvents.comingUp(in: viewContext) }
        }
        #if os(iOS)
        .sheet(item: $noteBeingEdited) { note in
            NoteEditSheet(note: note) {
                noteBeingEdited = nil
                reload()
            }
        }
        #endif
    }

    private var notesColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            filterPicker.padding(.horizontal, 16)
            notesList(scrolls: true)
        }
    }

    private var filterPicker: some View {
        Picker("Show", selection: $filter) {
            ForEach(Filter.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }

    @ViewBuilder
    private func notesList(scrolls: Bool) -> some View {
        let shown = shownNotes
        if shown.isEmpty {
            ContentUnavailableView(
                "No class notes yet",
                systemImage: "note.text",
                description: Text("Notes about the whole class or a group show here. Use Add a note to write one.")
            )
            .frame(maxWidth: .infinity, minHeight: 200)
        } else if scrolls {
            List(shown) { item in noteRow(item) }
                .listStyle(.plain)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                if !scrolls { filterPicker.padding(.bottom, 8) }
                ForEach(shown) { item in
                    noteRow(item)
                    Divider()
                }
            }
        }
    }

    private func noteRow(_ item: UnifiedObservationItem) -> some View {
        Button {
            if case .note(let note) = item.source { edit(note) }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.body)
                    .lineLimit(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(rowLine(item))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// "Dec 10 · Whole class", "Dec 9 · Maya S, Ben R".
    private func rowLine(_ item: UnifiedObservationItem) -> String {
        let day = item.date.formatted(.dateTime.month(.abbreviated).day())
        guard !item.studentIDs.isEmpty else { return "\(day) · Whole class" }
        let names = item.studentIDs.compactMap { dependencies.roster.student(id: $0)?.shortName }
        return ([day] + [names.joined(separator: ", ")]).joined(separator: " · ")
    }

    private var comingUpColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Coming up")
                    .font(.headline)
                Spacer()
                Button("Add an event", systemImage: "plus") { isAddingEvent = true }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            if events.isEmpty {
                Text("Nothing on the school calendar in the next four weeks.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(events) { event in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(event.day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 92, alignment: .leading)
                        Text(event.text)
                            .font(.subheadline)
                    }
                }
            }
        }
        .padding(16)
        .background(.background.secondary, in: .rect(cornerRadius: 14))
        .padding(.trailing, 16)
    }

    private func edit(_ note: CDNote) {
        #if os(macOS)
        if let id = note.id { openWindow(id: "NoteEditorWindow", value: id) }
        #else
        noteBeingEdited = note
        #endif
    }

    private func reload() {
        notes = ObservationsDataLoader.loadAllNotes(context: viewContext).filter { $0.studentIDs.count != 1 }
        events = WholeClassEvents.comingUp(in: viewContext)
    }
}
