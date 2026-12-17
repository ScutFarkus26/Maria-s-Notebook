// MeetingEditForm.swift
// The one editor for a saved meeting: its day, Completed, and its notes.

import SwiftUI
import CoreData

/// Edits a saved meeting (`CDStudentMeeting`) in place. Shown inside a
/// navigation stack, whose toolbar gets Cancel and Save: the student's
/// meeting history opens it in a sheet of its own, and `MeetingDetailSheet`
/// switches to it from its Edit button.
///
/// Only the record changes (`MeetingEdit`); the meeting's booking, goals and
/// work reviews are left alone.
struct MeetingEditForm: View {
    let meeting: CDStudentMeeting
    /// Called with true after a save, false on Cancel.
    let onFinish: (_ saved: Bool) -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dependencies) private var dependencies

    @State private var edit: MeetingEdit
    /// The day as the form opened, so a meeting that somehow sits on a day
    /// still to come keeps it unless the day is changed here.
    private let openedDay: Date

    init(meeting: CDStudentMeeting, onFinish: @escaping (_ saved: Bool) -> Void) {
        self.meeting = meeting
        self.onFinish = onFinish
        let edit = MeetingEdit(meeting)
        _edit = State(initialValue: edit)
        openedDay = edit.date
    }

    /// No day still to come, though one the meeting already has stays allowed.
    private var latestDay: Date {
        max(Date(), openedDay)
    }

    var body: some View {
        Form {
            Section {
                DatePicker("Date", selection: $edit.date, in: ...latestDay, displayedComponents: .date)
                Toggle("Completed", isOn: $edit.completed)
            }
            Section("Student reflection") {
                field("What went well? What was hard?", text: $edit.reflection)
            }
            Section("Focus") {
                field("What she's working toward", text: $edit.focus)
            }
            Section("Lesson requests") {
                field("Lessons she asked for", text: $edit.requests)
            }
            Section("Guide notes (private)") {
                field("Notes only you see", text: $edit.guideNotes)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Edit Meeting")
        #if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { onFinish(false) }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 480)
        #endif
    }

    private func field(_ prompt: String, text: Binding<String>) -> some View {
        TextField(prompt, text: text, axis: .vertical)
            .lineLimit(2...8)
            .labelsHidden()
    }

    /// Saves, and stays open if the save fails (the save coordinator says so).
    private func save() {
        guard !edit.apply(to: meeting).isEmpty else {
            onFinish(false)
            return
        }
        if dependencies.saveCoordinator.save(viewContext, reason: "Edit meeting") {
            onFinish(true)
        }
    }
}
