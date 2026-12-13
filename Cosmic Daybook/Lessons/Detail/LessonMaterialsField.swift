// LessonMaterialsField.swift
// The lesson's materials on its page (plan "Ready for tomorrow"), under the
// nickname: one per line, read and edited in place, saved when the guide
// leaves the field. "Ready for <day>" lists them under Check the shelf;
// Claude's update_lesson writes the same field.

import CoreData
import SwiftUI

struct LessonMaterialsField: View {
    @ObservedObject var lesson: CDLesson

    @Environment(\.managedObjectContext) private var viewContext
    @State private var text = ""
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
        .onChange(of: lesson.objectID) { load() }
        .onChange(of: isFocused) { wasFocused, _ in
            if wasFocused { save() }
        }
        .onDisappear { if isFocused { save() } }
    }

    private func load() {
        text = lesson.materials
    }

    private func save() {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let newValue = lines.joined(separator: "\n")
        guard newValue != lesson.materialsItems.joined(separator: "\n") else { return }
        let before = lesson.materials
        lesson.materials = newValue
        guard viewContext.safeSave() else {
            lesson.materials = before
            load()
            ToastService.shared.showError("Couldn't save the materials. Try again.")
            return
        }
        text = newValue
    }
}
