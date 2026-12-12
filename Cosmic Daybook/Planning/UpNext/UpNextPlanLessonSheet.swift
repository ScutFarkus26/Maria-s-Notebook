//
//  UpNextPlanLessonSheet.swift
//  Cosmic Daybook
//
//  Plan a lesson: Danny's own lesson for some children on a day he aims
//  for. It goes on the calendar as an ordinary plan and Up next treats it as
//  a target: it goes first that day, covers the subject, and the rest of the
//  week plans around it. A History lesson counts as Geography or Biology.
//

import SwiftUI

struct UpNextPlanLessonSheet: View {
    let model: UpNextTodayModel
    let onClose: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @State private var lessonID: String?
    @State private var children: Set<String> = []
    @State private var day: Date?
    @State private var countsAs: UpNextSubject = .geography
    @State private var search = ""
    @State private var failure: String?
    /// Asked first when the plan gives a child two lessons in one half day.
    @State private var halfDayQuestion: String?

    var body: some View {
        NavigationStack {
            Form {
                lessonSection
                childrenSection
                daySection
                if let lessonID, model.isHistory(lessonID) {
                    Section("Counts as their") {
                        Picker("Counts as", selection: $countsAs) {
                            Text("Geography lesson").tag(UpNextSubject.geography)
                            Text("Biology lesson").tag(UpNextSubject.biology)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                }
                changesSection
                if let failure {
                    Text(failure).foregroundStyle(.red).font(.caption)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Plan a lesson")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onClose) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add to line") { add(confirmed: false) }
                        .disabled(lessonID == nil || children.isEmpty || day == nil)
                }
            }
        }
        .alert("Two lessons in one half day", isPresented: Binding(
            get: { halfDayQuestion != nil }, set: { if !$0 { halfDayQuestion = nil } }
        )) {
            Button("Plan It") { add(confirmed: true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(halfDayQuestion ?? "")
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 600)
        #endif
        .onAppear { day = model.aimForDays.dropFirst().first ?? model.aimForDays.first }
    }

    // MARK: - Sections

    private var lessonSection: some View {
        Section("Lesson") {
            TextField("Find a lesson", text: $search)
            let matches = model.plannableLessons.filter {
                search.isEmpty ? $0.id == lessonID : $0.name.localizedCaseInsensitiveContains(search)
            }
            ForEach(matches.prefix(8), id: \.id) { lesson in
                Button {
                    lessonID = lesson.id
                    search = ""
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(lesson.name)
                            Text("\(lesson.strand.area) · \(lesson.strand.sequence)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if lesson.id == lessonID { Image(systemName: "checkmark") }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var childrenSection: some View {
        Section("Children") {
            ForEach(model.lineChildren, id: \.id) { child in
                Toggle(child.name, isOn: Binding(
                    get: { children.contains(child.id) },
                    set: { on in if on { children.insert(child.id) } else { children.remove(child.id) } }
                ))
            }
        }
    }

    private var daySection: some View {
        Section("Aim for") {
            Picker("Day", selection: $day) {
                ForEach(model.aimForDays, id: \.self) { option in
                    Text(UpNextWords.shortDay(option)).tag(Optional(option))
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    @ViewBuilder
    private var changesSection: some View {
        if let lessonID, let day, !children.isEmpty {
            let lines = model.whatChanges(
                lessonID: lessonID, children: Array(children), day: day,
                countsAs: model.isHistory(lessonID) ? countsAs : nil
            )
            Section("What changes") {
                ForEach(lines, id: \.self) { Text($0).font(.callout) }
            }
        }
    }

    private func add(confirmed: Bool) {
        guard let lessonID, let day else { return }
        if !confirmed,
           let question = model.halfDayQuestion(lessonID: lessonID, children: Array(children), day: day) {
            halfDayQuestion = question
            return
        }
        do {
            try model.addTarget(
                lessonID: lessonID, children: Array(children), day: day,
                countsAs: model.isHistory(lessonID) ? countsAs : nil, context: viewContext
            )
            onClose()
        } catch {
            failure = (error as? LocalizedError)?.errorDescription ?? "Couldn't plan the lesson. Try again."
        }
    }
}
