// LessonMaterialsField.swift
// The lesson's materials on its page (plan "Ready for tomorrow"), under the
// nickname: one per line, read and edited in place, saved when the guide
// leaves the field, or the page. "Ready for <day>" lists them under Check
// the shelf; Claude's update_lesson writes the same field, and a change
// from there or from sync shows at once unless the guide is typing here.

import CoreData
import SwiftUI

struct LessonMaterialsField: View {
    @ObservedObject var lesson: CDLesson

    @Environment(\.managedObjectContext) private var viewContext
    @State private var text = ""
    /// The lesson `text` was read from: an edit saves only to that one.
    @State private var loadedFrom: NSManagedObjectID?
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Materials")
                .foregroundStyle(.secondary)
                .frame(minWidth: 72, alignment: .leading)
            TextField("Materials", text: $text, prompt: Text("What to set out, one per line"), axis: .vertical)
                .textFieldStyle(.plain)
                .labelsHidden()
                .lineLimit(1...8)
                .focused($isFocused)
        }
        .font(AppTheme.ScaledFont.callout)
        .frame(minHeight: 32)
        .onAppear(perform: load)
        .onChange(of: lesson.objectID) { old, _ in
            // Another lesson in the same place: an edit still open goes to
            // the lesson it was typed for.
            if let previous = viewContext.existing(CDLesson.self, old) { save(to: previous) }
            load()
        }
        .onChange(of: lesson.materials) {
            if !isFocused { load() }
        }
        .onChange(of: isFocused) { wasFocused, _ in
            if wasFocused { save() }
        }
        // Focus may already be gone by now; `save` does nothing unchanged.
        .onDisappear { save() }
    }

    private func load() {
        text = lesson.materials
        loadedFrom = lesson.objectID
    }

    private func save() { save(to: lesson) }

    private func save(to target: CDLesson) {
        guard !target.isDeleted, target.objectID == loadedFrom else { return }
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let newValue = lines.joined(separator: "\n")
        guard newValue != target.materialsItems.joined(separator: "\n") else { return }
        let before = target.materials
        target.materials = newValue
        guard viewContext.safeSave() else {
            target.materials = before
            if target == lesson { load() }
            ToastService.shared.showError("Couldn't save the materials. Try again.")
            return
        }
        if target == lesson { text = newValue }
    }
}
