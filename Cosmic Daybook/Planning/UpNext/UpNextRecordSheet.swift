//
//  UpNextRecordSheet.swift
//  Cosmic Daybook
//
//  Given on a Today lesson row: what each child needs next (Practice,
//  Follow-up, Nothing or Not ready), with the next lesson in her strand for
//  a lesson in the line, and an optional note (a quick note by default,
//  `UpNextRecording.notesAreQuickNotes`). An absent child shows as "Absent,
//  stays planned" and is not recorded. Done records it. Also the Not ready /
//  Not today picker and the "Were they given?" review.
//

import SwiftUI

struct UpNextRecordSheet: View {
    let model: UpNextTodayModel
    let given: UpNextGiven
    /// Called with the line to show after Done, or nil after Cancel.
    let onClose: (String?) -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dependencies) private var dependencies
    @State private var choices: [String: UpNextRecordChoice] = [:]
    @State private var note = ""
    @State private var followUpTitle = ""
    @State private var failure: String?

    private var hereChildren: [UpNextRecordChild] { given.children.filter { !$0.isAbsent } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        if let header = given.header {
                            Text(header)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(given.lessonName).font(.headline)
                    }
                }
                Section("What each child needs next") {
                    ForEach(given.children) { child in
                        if child.isAbsent {
                            absentRow(child)
                        } else {
                            childRow(child)
                        }
                    }
                }
                if hereChildren.contains(where: { choices[$0.id] == .followUp }) {
                    Section("Follow-up work") {
                        TextField("What to do (optional)", text: $followUpTitle)
                    }
                }
                Section {
                    TextField("How it went", text: $note, axis: .vertical)
                        .lineLimit(2...5)
                } header: {
                    Text("Quick note (optional)")
                } footer: {
                    if UpNextRecording.notesAreQuickNotes {
                        Text("Saved as a quick note, so the end-of-day check asks you for the rest.")
                    }
                }
                if let failure {
                    Text(failure).foregroundStyle(.red).font(.caption)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Given")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { onClose(nil) } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: record).disabled(hereChildren.isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
        #endif
    }

    private func absentRow(_ child: UpNextRecordChild) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(child.name)
                .font(.subheadline.weight(.semibold))
                .strikethrough()
                .foregroundStyle(.secondary)
            Text("Absent, stays planned")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func childRow(_ child: UpNextRecordChild) -> some View {
        let choice = choices[child.id] ?? .practice
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(child.name).font(.subheadline.weight(.semibold))
                if let check = child.checkFirst {
                    Text(check)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            Picker(child.name, selection: Binding(
                get: { choices[child.id] ?? .practice },
                set: { choices[child.id] = $0 }
            )) {
                ForEach(UpNextRecordChoice.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text(line(for: choice, child: child))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }

    private func line(for choice: UpNextRecordChoice, child: UpNextRecordChild) -> String {
        let first = child.name.split(separator: " ").first.map(String.init) ?? child.name
        let inLine = given.card?.pick.children.contains { $0.caseInsensitiveCompare(child.id) == .orderedSame } == true
        guard inLine else {
            // A lesson outside the line (an adolescent lesson, one Up next didn't pick).
            switch choice {
            case .practice: return "\(first) gets practice work for this lesson."
            case .followUp: return "\(first) gets follow-up work for this lesson."
            case .nothing: return "\(first) is ready for the next lesson."
            case .notReady: return "\(first) isn't recorded and stays planned for this lesson."
            }
        }
        if choice == .notReady {
            return "\(first) comes off this lesson and is first in line for it next time."
        }
        let next = model.nextInStrandLine(after: given.lessonID) ?? "This was the last lesson in the strand."
        switch choice {
        case .practice: return next + " This practice shows as \"check first\"."
        case .followUp: return next + " The follow-up work shows as \"check first\"."
        default: return next
        }
    }

    private func record() {
        do {
            let all = choices.merging(
                hereChildren.map { ($0.id, UpNextRecordChoice.practice) }, uniquingKeysWith: { mine, _ in mine }
            )
            let line = try model.record(
                given, UpNextRecording(choices: all, note: note, followUpTitle: followUpTitle),
                context: viewContext, saveCoordinator: dependencies.saveCoordinator
            )
            onClose(line)
        } catch {
            failure = (error as? LocalizedError)?.errorDescription ?? "Couldn't record the lesson. Try again."
        }
    }
}

/// Not ready… / Not today…: which children come off today's lesson.
struct UpNextTakeOffSheet: View {
    let model: UpNextTodayModel
    let request: UpNextTakeOff
    let onClose: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @State private var chosen: Set<String> = []
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(request.card.children) { child in
                        Toggle(child.name, isOn: Binding(
                            get: { chosen.contains(child.id) },
                            set: { on in if on { chosen.insert(child.id) } else { chosen.remove(child.id) } }
                        ))
                    }
                } header: {
                    Text(request.card.lessonName)
                } footer: {
                    Text(request.notReady
                         ? "She comes off this lesson and is first in line for it next time. "
                            + "Her practice stays open. Twice not ready on one lesson asks you what to do."
                         : "She's skipped today, deep in her work. It doesn't count as not ready.")
                }
                if let failure {
                    Text(failure).foregroundStyle(.red).font(.caption)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(request.notReady ? "Not ready" : "Not today")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onClose) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: apply).disabled(chosen.isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 360, minHeight: 320)
        #endif
        .onAppear {
            if request.card.children.count == 1 { chosen = [request.card.children[0].id] }
        }
    }

    private func apply() {
        do {
            try model.takeOff(chosen, from: request.card, notReady: request.notReady, context: viewContext)
            onClose()
        } catch {
            failure = (error as? LocalizedError)?.errorDescription ?? "Couldn't save the change. Try again."
        }
    }
}

/// "Were they given?": each earlier plan nobody recorded, answered one by one.
struct UpNextReviewSheet: View {
    let model: UpNextTodayModel
    let onClose: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dependencies) private var dependencies
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.unrecordedItems) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(item.lessonName).font(.subheadline.weight(.semibold))
                            Text("\(UpNextWords.shortDay(item.day)) · \(item.childNames)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            HStack {
                                Button("Given") { given(item) }
                                    .buttonStyle(.borderedProminent)
                                Button("Not given") { model.answerNotGiven(item, context: viewContext) }
                                    .buttonStyle(.bordered)
                            }
                            .controlSize(.small)
                        }
                        .padding(.vertical, 2)
                    }
                } footer: {
                    Text("Given records it on the day it was planned. Not given leaves the plan where it is, "
                         + "and the lesson goes back in the line.")
                }
                if let failure {
                    Text(failure).foregroundStyle(.red).font(.caption)
                }
            }
            .navigationTitle("Were they given?")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: onClose) }
            }
            .overlay {
                if model.unrecordedItems.isEmpty {
                    ContentUnavailableView("All answered", systemImage: "checkmark.circle")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
        #endif
    }

    private func given(_ item: UpNextTodayModel.UnrecordedItem) {
        do {
            try model.answerGiven(item, context: viewContext, saveCoordinator: dependencies.saveCoordinator)
        } catch {
            failure = (error as? LocalizedError)?.errorDescription ?? "Couldn't record the lesson. Try again."
        }
    }
}
