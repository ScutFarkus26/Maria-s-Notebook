// NewTodoForm.swift
// Elegant full-screen todo list view inspired by Things and Bear

import SwiftUI
import CoreData

// MARK: - New Todo Form

struct NewTodoForm: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dependencies) private var dependencies

    private var allStudents: [CDStudent] {
        dependencies.roster.enrolled
    }

    /// The children the Students row offers, each with her id.
    private var pickableStudents: [(sid: UUID, student: CDStudent)] {
        allStudents.compactMap { student in student.id.map { (sid: $0, student: student) } }
    }

    /// Optional initial title from the command bar
    private let initialTitle: String

    /// `initialScheduledDate` is the When date the form starts with, e.g. the
    /// day Today is showing.
    init(initialTitle: String = "", initialScheduledDate: Date? = nil) {
        self.initialTitle = initialTitle
        title = initialTitle
        _scheduledDate = State(initialValue: initialScheduledDate)
    }

    @State private var title: String
    @State private var notes = ""
    @State private var dueDate: Date?
    @State private var scheduledDate: Date?
    @State private var recurrence: RecurrencePattern = .none
    @State private var repeatAfterCompletion = false
    @State private var customIntervalDays = 7
    @State private var selectedStudentIDs: Set<UUID> = []
    @State private var estimatedHours = 0
    @State private var estimatedMinutes = 0
    @State private var isCreatingTodo = false

    var body: some View {
        Form {
            // Title & Notes
            Section {
                TextField("What do you need to do?", text: $title)
                    .font(AppTheme.ScaledFont.titleSmall)

                TextField("Notes", text: $notes, axis: .vertical)
                    .lineLimit(3...6)
                    .font(AppTheme.ScaledFont.body)
            }

            // Students
            if !allStudents.isEmpty {
                Section("Students") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            // Children with no id can't be picked: a stand-in id
                            // made a new one every time the row was drawn.
                            ForEach(pickableStudents, id: \.sid) { pick in
                                let (sid, student) = pick
                                let isSelected = selectedStudentIDs.contains(sid)
                                Button {
                                    if isSelected {
                                        selectedStudentIDs.remove(sid)
                                    } else {
                                        selectedStudentIDs.insert(sid)
                                    }
                                } label: {
                                    Text(student.shortName)
                                        .font(AppTheme.ScaledFont.caption)
                                        .fontWeight(isSelected ? .semibold : .regular)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(
                                            isSelected
                                                ? Color.accentColor
                                                : Color.secondary.opacity(UIConstants.OpacityConstants.light)
                                        )
                                        .foregroundStyle(isSelected ? .white : .primary)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            // CDSchedule
            Section("Schedule") {
                HStack {
                    Text("When")
                    Spacer()
                    TodoSchedulePickerButton(
                        scheduledDate: $scheduledDate,
                        dueDate: $dueDate,
                        isSomeday: .constant(false)
                    )
                }

                Picker("Repeats", selection: $recurrence) {
                    ForEach(RecurrencePattern.allCases, id: \.self) { pattern in
                        Text(pattern.rawValue).tag(pattern)
                    }
                }

                if recurrence != .none {
                    Toggle("Repeat after completion", isOn: $repeatAfterCompletion)
                    if recurrence == .custom {
                        Stepper("Every \(customIntervalDays) days", value: $customIntervalDays, in: 1...365)
                    }
                }
            }

            // Time Estimate
            Section("Time Estimate") {
                HStack {
                    Picker("Hours", selection: $estimatedHours) {
                        ForEach(0..<13) { h in Text("\(h)h").tag(h) }
                    }
                    .pickerStyle(.menu)
                    Picker("Minutes", selection: $estimatedMinutes) {
                        ForEach([0, 5, 10, 15, 20, 30, 45], id: \.self) { m in Text("\(m)m").tag(m) }
                    }
                    .pickerStyle(.menu)
                }
            }

            // Create
            Section {
                Button {
                    createTodo()
                } label: {
                    HStack {
                        Spacer()
                        if isCreatingTodo {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Label("Create To-do", systemImage: "plus.circle.fill")
                            .font(AppTheme.ScaledFont.calloutSemibold)
                        Spacer()
                    }
                }
                .disabled(title.trimmed().isEmpty || isCreatingTodo)
                .keyboardShortcut(.defaultAction)
            }
        }
        .formStyle(.grouped)
        .saveErrorAlert()
    }

    private func createTodo() {
        isCreatingTodo = true
        defer { isCreatingTodo = false }
        let resolvedStudentIDs = resolveStudentIDs()
        let resolvedStudentNames = allStudents
            .filter { resolvedStudentIDs.contains($0.id ?? UUID()) }
            .map(\.fullName)
        let resolvedTags = TodoTagHelper.syncStudentTags(
            existingTags: [],
            studentNames: resolvedStudentNames
        )

        let todo = CDTodoItem(context: viewContext)
        todo.title = title.trimmed()
        todo.notes = notes.trimmed()
        todo.studentIDsArray = resolvedStudentIDs.map(\.uuidString)
        todo.dueDate = dueDate
        todo.scheduledDate = scheduledDate
        todo.recurrence = recurrence
        todo.repeatAfterCompletion = repeatAfterCompletion
        if recurrence == .custom {
            todo.customIntervalDays = Int64(customIntervalDays)
        }

        todo.tagsArray = resolvedTags

        let totalEstimated = estimatedHours * 60 + estimatedMinutes
        if totalEstimated > 0 {
            todo.estimatedMinutes = Int64(totalEstimated)
        }

        guard dependencies.saveCoordinator.save(viewContext, reason: "Create todo") else {
            // The coordinator's alert says it didn't save; the form stays
            // open with what she typed, and the unsaved todo is taken back
            // so trying again doesn't make two.
            viewContext.delete(todo)
            return
        }
        dismiss()
    }

    private func resolveStudentIDs() -> Set<UUID> {
        // Use only manually-selected students. AI suggestions are available
        // via the "Suggest" button in the edit sheet after creation.
        selectedStudentIDs
    }
}
