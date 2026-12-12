//
//  UpNextMarkReadySheet.swift
//  Cosmic Daybook
//
//  Mark ready: a lesson in a "When ready" subject (Language by default) is
//  ready for some children. It goes in the Inbox for them with no day
//  (`UpNextReadyWriter`), and Up next gives it in turn with their other
//  subjects, grouping children ready for the same lesson.
//

import SwiftUI

struct UpNextMarkReadySheet: View {
    let model: UpNextTodayModel
    /// The child the sheet opened for (from the week grid), already chosen.
    var child: UpNextChild?
    var subject: UpNextSubject?
    let onClose: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @State private var chosenSubject: UpNextSubject = .language
    @State private var lessonID: String?
    @State private var children: Set<String> = []
    @State private var search = ""
    @State private var failure: String?

    private var whenReadySubjects: [UpNextSubject] {
        UpNextSubject.allCases.filter { model.mode($0) == .whenReady }
    }

    var body: some View {
        NavigationStack {
            Form {
                if whenReadySubjects.count > 1 {
                    Picker("Subject", selection: $chosenSubject) {
                        ForEach(whenReadySubjects, id: \.self) { Text($0.title).tag($0) }
                    }
                }
                if let child {
                    let ready = model.readyLessonNames(child: child.id, subject: chosenSubject)
                    Section("Ready for \(child.name) now") {
                        if ready.isEmpty {
                            Text("Nothing yet.").foregroundStyle(.secondary)
                        } else {
                            ForEach(ready, id: \.self) { Text($0) }
                        }
                    }
                }
                lessonSection
                childrenSection
                if let failure {
                    Text(failure).foregroundStyle(.red).font(.scaled(.caption, mac: 12))
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Mark ready")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onClose) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Mark ready", action: save).disabled(lessonID == nil || children.isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 560)
        #endif
        .onAppear {
            chosenSubject = subject ?? whenReadySubjects.first ?? .language
            if let child { children = [child.id] }
        }
    }

    private var lessonSection: some View {
        Section {
            TextField("Find a lesson", text: $search)
            let matches = model.readyCandidates(chosenSubject).filter {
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
                            Text(lesson.strand.sequence).font(.scaled(.caption, mac: 12)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if lesson.id == lessonID { Image(systemName: "checkmark") }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("Lesson")
        } footer: {
            Text("It goes in the Inbox for them with no day. Up next gives it in turn with their other subjects.")
        }
    }

    private var childrenSection: some View {
        Section("Ready for") {
            // Up next plans no When ready subject for the adolescents.
            ForEach(model.lineChildren.filter { !$0.isAdolescent }, id: \.id) { option in
                Toggle(option.name, isOn: Binding(
                    get: { children.contains(option.id) },
                    set: { on in if on { children.insert(option.id) } else { children.remove(option.id) } }
                ))
            }
        }
    }

    private func save() {
        guard let lessonID else { return }
        do {
            try model.markReady(lessonID: lessonID, children: Array(children), context: viewContext)
            onClose()
        } catch {
            failure = (error as? LocalizedError)?.errorDescription ?? "Couldn't mark the lesson ready. Try again."
        }
    }
}
