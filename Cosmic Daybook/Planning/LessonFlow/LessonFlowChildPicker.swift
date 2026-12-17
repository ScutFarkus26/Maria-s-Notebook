// LessonFlowChildPicker.swift
// "Add Children…" on the lesson sheet: the class list his old presentation
// screen used (`StudentPickerPopover`, the children on the lesson first,
// then the ones ready for it, then everyone else, with search). The ones
// ticked when it closes join the lesson and the ones unticked come off it
// (`LessonFlowRoster`), saved at once.

import CoreData
import SwiftUI

struct LessonFlowChildPicker: View {
    let plan: CDLessonAssignment
    /// After the change is saved.
    let onSaved: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator
    @Environment(\.dependencies) private var dependencies
    @Environment(\.dismiss) private var dismiss

    @State private var picked: Set<UUID> = []
    @State private var loaded = false

    var body: some View {
        StudentPickerPopover(
            students: dependencies.roster.enrolled,
            selectedIDs: $picked,
            onDone: { dismiss() },
            allowsCreatingStudents: false,
            lessonOnRecord: plan.lesson,
            formerStudents: .shownIfSelected,
            arrangement: .selectedThenReady
        )
        .padding(12)
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 520)
        #endif
        .onAppear {
            guard !loaded else { return }
            loaded = true
            picked = Set(plan.resolvedStudentIDs)
        }
        .onDisappear(perform: save)
    }

    /// The children ticked join; the ones unticked come off (never the last).
    private func save() {
        guard loaded, !plan.isDeleted, !plan.isPresented else { return }
        let have = plan.resolvedStudentIDs
        let joining = dependencies.roster.enrolled.compactMap(\.id).filter { picked.contains($0) && !have.contains($0) }
        let leaving = have.filter { !picked.contains($0) }
        guard !joining.isEmpty || !leaving.isEmpty else { return }
        LessonFlowRoster.add(joining, to: plan, context: viewContext)
        for child in leaving { LessonFlowRoster.remove(child, from: plan, context: viewContext) }
        guard saveCoordinator.save(viewContext, reason: "Change who is in a lesson") else { return }
        onSaved()
    }
}
