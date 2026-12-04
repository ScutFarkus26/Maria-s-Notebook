// ParshaLinkEditorSheet.swift
// Add or edit one of a lesson's links (plan "Jewish school add-on", step 3):
// a parsha or a chag, picked from the year's list, and the how-to note.
// Replaces the one-parsha-per-lesson TagLessonToParshaSheet.

import SwiftUI

/// What the editor fills in: a new link, or one already there.
struct LinkDraft: Identifiable {
    let id = UUID()
    /// The link being edited; nil for a new one.
    var connection: CDParshaConnection?
    var key: String
    var note: String

    init(connection: CDParshaConnection? = nil) {
        self.connection = connection
        key = connection?.key ?? ""
        note = connection?.note ?? ""
    }
}

struct ParshaLinkEditorSheet: View {
    @State var draft: LinkDraft
    let lessonName: String
    let onSave: (LinkDraft) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    init(draft: LinkDraft, lessonName: String, onSave: @escaping (LinkDraft) -> Void) {
        _draft = State(initialValue: draft)
        self.lessonName = lessonName
        self.onSave = onSave
    }

    /// One key the picker offers.
    private struct Choice {
        let key: String
        let title: String
        let group: String
    }

    /// Every choice: the chagim, then the parshiyot in the year's order.
    private static let choices: [Choice] =
        ChagCalendar.all.map { Choice(key: $0.key, title: $0.name, group: "Chagim") }
        + HebrewParshaService.pickerKeys.map {
            Choice(key: $0, title: HebrewParshaService.displayName(forKey: $0), group: "Parshiyot")
        }

    private var filtered: [Choice] {
        let query = search.trimmed()
        guard !query.isEmpty else { return Self.choices }
        return Self.choices.filter { $0.title.localizedStandardContains(query) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("How to bring it in") {
                    TextField(
                        "For example: Joseph stores grain for the famine. Pairs with Where do we get our bread?",
                        text: $draft.note, axis: .vertical
                    )
                    .lineLimit(2...6)
                }
                Section {
                    TextField("Find a parsha or chag", text: $search)
                    ForEach(["Chagim", "Parshiyot"], id: \.self) { group in
                        let items = filtered.filter { $0.group == group }
                        if !items.isEmpty {
                            Text(group.uppercased())
                                .font(AppTheme.ScaledFont.captionSmallSemibold)
                                .foregroundStyle(.secondary)
                            ForEach(items, id: \.key) { item in
                                choiceRow(item.key, item.title)
                            }
                        }
                    }
                } header: {
                    Text("Parsha or chag")
                }
            }
            .formStyle(.grouped)
            .navigationTitle(draft.connection == nil ? "Add a connection" : "Edit connection")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(draft)
                        dismiss()
                    }
                    .disabled(draft.key.isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 520)
        #endif
    }

    private func choiceRow(_ key: String, _ title: String) -> some View {
        Button {
            draft.key = key
        } label: {
            HStack {
                Text(title)
                if let season = ParshaLinkKey.season(of: key) {
                    Text(season).font(AppTheme.ScaledFont.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if draft.key == key {
                    Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                        .accessibilityLabel("Chosen")
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
