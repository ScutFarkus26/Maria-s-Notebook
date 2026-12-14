// LessonNicknameField.swift
// Under a lesson's name (plan "Lessons view A + Albums fold"): a quiet
// inline field for what the guide calls it with the children, and, once
// there is a nickname or a practice line, one for the short practice
// instruction (schema 29, plan "Work page"). Both are printed on the work
// list as "Practice · <nickname>: <practice line>". Each saves when the
// guide presses Return or leaves the field, or the page; Claude's
// update_lesson writes the same two fields, and a change from there or from
// sync shows at once unless the guide is typing here.

import CoreData
import SwiftUI

struct LessonNicknameField: View {
    @ObservedObject var lesson: CDLesson

    @Environment(\.managedObjectContext) private var viewContext
    @State private var nickname = ""
    @State private var practiceLine = ""
    @FocusState private var focused: Field?
    /// The lesson the text was read from: an edit saves only to that one.
    @State private var loadedFrom: NSManagedObjectID?

    private enum Field { case nickname, practice }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            row("Nickname", prompt: "Add a nickname for the work list", text: $nickname, field: .nickname)
            if showsPracticeLine {
                row("Practice", prompt: "What to do when practicing", text: $practiceLine, field: .practice)
            }
        }
        .font(AppTheme.ScaledFont.callout)
        .onAppear(perform: load)
        .onChange(of: lesson.objectID) { old, _ in
            // Another lesson in the same place: an edit still open goes to
            // the lesson it was typed for.
            if let previous = viewContext.existing(CDLesson.self, old) { save(to: previous) }
            load()
        }
        .onChange(of: lesson.nickname) { if focused == nil { load() } }
        .onChange(of: lesson.practiceLine) { if focused == nil { load() } }
        .onChange(of: focused) { old, _ in
            if old != nil { save() }
        }
        // Focus may already be gone by now; `save` does nothing unchanged.
        .onDisappear { save() }
    }

    private var showsPracticeLine: Bool {
        !nickname.trimmed().isEmpty || !(lesson.practiceLine ?? "").trimmed().isEmpty || focused == .practice
    }

    private func row(_ label: String, prompt: String, text: Binding<String>, field: Field) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(minWidth: 72, alignment: .leading)
            TextField(label, text: text, prompt: Text(prompt))
                .textFieldStyle(.plain)
                .labelsHidden()
                .focused($focused, equals: field)
                .submitLabel(.done)
                .onSubmit { save() }
        }
        .frame(minHeight: 32)
    }

    private func load() {
        nickname = lesson.nickname ?? ""
        practiceLine = lesson.practiceLine ?? ""
        loadedFrom = lesson.objectID
    }

    private func save() { save(to: lesson) }

    private func save(to target: CDLesson) {
        guard !target.isDeleted, target.objectID == loadedFrom else { return }
        let newName = nickname.trimmed()
        let newLine = practiceLine.trimmed()
        let storedName = (target.nickname ?? "").trimmed()
        let storedLine = (target.practiceLine ?? "").trimmed()
        guard newName != storedName || newLine != storedLine else { return }
        let before = (target.nickname, target.practiceLine)
        target.nickname = newName.isEmpty ? nil : newName
        target.practiceLine = newLine.isEmpty ? nil : newLine
        guard viewContext.safeSave() else {
            target.nickname = before.0
            target.practiceLine = before.1
            if target == lesson { load() }
            ToastService.shared.showError("Couldn't save the nickname. Try again.")
            return
        }
    }
}
