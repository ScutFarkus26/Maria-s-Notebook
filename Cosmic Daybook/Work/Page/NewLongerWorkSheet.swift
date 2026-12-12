// NewLongerWorkSheet.swift
// "+ New" on the Work page (2026-12-10): start a report, project or book
// club for one child or several. Kind, title (the book, for a book club),
// children, and a due date (the meeting date, for a book club). Each child
// gets her own copy, linked to the others, at the kind's first stage
// (`ReportStages.startLongerWork`).
// Plan: docs/Plans/Plan - Work page.md

import CoreData
import SwiftUI

struct NewLongerWorkSheet: View {
    let roster: [CDStudent]
    let preselected: UUID?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator
    @Environment(\.dependencies) private var dependencies

    @State private var kind: WorkKind = .report
    @State private var title = ""
    @State private var chosen: Set<UUID> = []
    @State private var hasDate = false
    @State private var date = Date()

    static let kinds: [WorkKind] = [.report, .research, .bookClub]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Kind", selection: $kind) {
                        ForEach(Self.kinds) { kind in
                            Text(ChildrenWorkRules.tag(for: kind)).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                    TextField(kind == .bookClub ? "Book" : "Title", text: $title)
                } footer: {
                    Text("Stages: \((ReportStages.stageTitles(for: kind) ?? []).joined(separator: ", "))")
                }
                Section(chosen.count > 1 ? "Children (\(chosen.count))" : "Children (one or more)") {
                    childChips
                }
                Section {
                    Toggle(kind == .bookClub ? "Meets on a day" : "Due on a day", isOn: $hasDate)
                    if hasDate {
                        DatePicker(kind == .bookClub ? "Meets" : "Due", selection: $date, displayedComponents: .date)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("New Work")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: add)
                        .disabled(title.trimmed().isEmpty || chosen.isEmpty)
                }
            }
        }
        .onAppear {
            if chosen.isEmpty, let preselected { chosen = [preselected] }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 480)
        #endif
    }

    private var childChips: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(roster.uniqueByID, id: \.objectID) { student in
                if let id = student.id {
                    let isOn = chosen.contains(id)
                    Button {
                        if isOn { chosen.remove(id) } else { chosen.insert(id) }
                    } label: {
                        Text(student.shortName)
                            .font(.scaled(.subheadline, mac: 14, weight: .semibold))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .foregroundStyle(isOn ? Color.white : Color.primary)
                            .background(Capsule().fill(isOn ? Color.accentColor : Color.primary.opacity(0.06)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func add() {
        let ids = roster.compactMap(\.id).filter { chosen.contains($0) }
        let transaction = ContextMutationTransaction(context: viewContext)
        let made = ReportStages.startLongerWork(
            kind: kind, title: title, studentIDs: ids, dueAt: hasDate ? date : nil, context: viewContext
        )
        guard !made.isEmpty,
              saveCoordinator.save(viewContext, reason: "Start longer work", alertOnFailure: false)
        else {
            transaction.rollback()
            dependencies.toastService.showError("Couldn't start it. Try again.")
            return
        }
        transaction.commit()
        dismiss()
    }
}
