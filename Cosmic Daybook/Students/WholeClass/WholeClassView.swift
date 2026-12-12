// WholeClassView.swift
// Students › Whole class (slim sidebar, 2026-12-12): the class's own page,
// at the top of the Students list. The header is the toolbar only: back to
// Students, "Whole class", the child count, and the Notes | Record tabs.
//
//   Notes   the class and group notes, and what is coming up
//   Record  the Class Grid: the class against the curriculum

import SwiftUI

struct WholeClassView: View {
    /// The Students list's selection for this page: no child has this ID.
    static let selectionID = UUID(uuidString: "00000000-0000-0000-0000-00000000C1A5")!

    /// Back to the Students list, where the page covers it (the Mac).
    var onBack: (() -> Void)?

    @Environment(\.dependencies) private var dependencies
    @AppStorage(UserDefaultsKeys.wholeClassTab) private var tabRaw = WholeClassTab.notes.rawValue
    @State private var isAddingNote = false

    private var tab: WholeClassTab { WholeClassTab(rawValue: tabRaw) ?? .notes }

    private var tabBinding: Binding<WholeClassTab> {
        Binding(get: { tab }, set: { tabRaw = $0.rawValue })
    }

    private var childCountLine: String {
        let count = dependencies.roster.enrolled.count
        return count == 1 ? "1 child" : "\(count) children"
    }

    var body: some View {
        Group {
            switch tab {
            case .notes: WholeClassNotesTab()
            case .record: WholeClassRecordTab()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Whole class")
        #if os(macOS)
        .navigationSubtitle(childCountLine)
        #endif
        .toolbar {
            if let onBack {
                ToolbarItem(placement: .navigation) {
                    Button(action: onBack) {
                        Label("Students", systemImage: "chevron.left")
                    }
                    .help("Back to Students")
                }
            }
            ToolbarItem(placement: .principal) {
                Picker("Whole class view", selection: tabBinding) {
                    ForEach(WholeClassTab.allCases) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            if tab == .notes {
                ToolbarItem(placement: .primaryAction) {
                    Button { isAddingNote = true } label: {
                        Label("Add a note", systemImage: "square.and.pencil")
                    }
                    .help("Write a note about the class or a group")
                }
            }
        }
        .sheet(isPresented: $isAddingNote) {
            QuickNoteSheet()
        }
    }
}

/// The Whole class row at the top of the Students list.
struct WholeClassRow: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "person.3.sequence")
                .foregroundStyle(.tint)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Whole class")
                    .font(.body.weight(.semibold))
                Text("Class notes and events · Record")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the class's notes, events and record")
    }
}
