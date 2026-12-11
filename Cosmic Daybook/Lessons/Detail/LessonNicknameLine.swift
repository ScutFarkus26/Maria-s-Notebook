// LessonNicknameLine.swift
// Under a lesson's name: what the guide calls it with the children and the
// short practice instruction (schema 29, plan "Work page"), both printed on
// the work list as "Practice · <nickname>: <practice line>". Edit opens a
// small sheet; Claude's update_lesson writes the same two fields.

import CoreData
import SwiftUI

struct LessonNicknameLine: View {
    @ObservedObject var lesson: CDLesson

    @Environment(\.managedObjectContext) private var viewContext
    @State private var isEditing = false
    @State private var nickname = ""
    @State private var practiceLine = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(summary)
                .font(AppTheme.ScaledFont.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(hasWords ? "Edit" : "Add a nickname") {
                nickname = lesson.nickname ?? ""
                practiceLine = lesson.practiceLine ?? ""
                isEditing = true
            }
            .buttonStyle(.borderless)
            .font(AppTheme.ScaledFont.callout)
        }
        .sheet(isPresented: $isEditing) { editor }
    }

    private var hasWords: Bool {
        !(lesson.nickname ?? "").trimmed().isEmpty || !(lesson.practiceLine ?? "").trimmed().isEmpty
    }

    /// "Children call it Racks and tubes: do a problem and write down what you used."
    private var summary: String {
        let name = (lesson.nickname ?? "").trimmed()
        let line = (lesson.practiceLine ?? "").trimmed()
        switch (name.isEmpty, line.isEmpty) {
        case (true, true): return "No nickname for the printed work list."
        case (false, true): return "Children call it \(name)."
        case (true, false): return "Practice: \(line)"
        case (false, false): return "Children call it \(name): \(line)"
        }
    }

    private var editor: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nickname, e.g. Racks and tubes", text: $nickname)
                } header: {
                    Text("What the children call it")
                }
                Section {
                    TextField("e.g. do a problem and write down what you used.", text: $practiceLine, axis: .vertical)
                } header: {
                    Text("What to do when practicing")
                } footer: {
                    Text("The printed work list reads it to the child after the nickname.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Nickname")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { isEditing = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 280)
        #endif
    }

    private func save() {
        let newName = nickname.trimmed()
        let newLine = practiceLine.trimmed()
        let before = (lesson.nickname, lesson.practiceLine)
        lesson.nickname = newName.isEmpty ? nil : newName
        lesson.practiceLine = newLine.isEmpty ? nil : newLine
        guard viewContext.safeSave() else {
            lesson.nickname = before.0
            lesson.practiceLine = before.1
            ToastService.shared.showError("Couldn't save the nickname. Try again.")
            return
        }
        isEditing = false
    }
}
