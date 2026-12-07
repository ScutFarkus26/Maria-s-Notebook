// StudentEditSheet.swift
// Edit on a child's page (students essentials 2026-12-03, items 14 and 18):
// the shared grouped form (`StudentProfileForm`) in a sheet, with Delete at
// the bottom of it rather than beside Edit. The page used to swap its
// overview for an inline editor with a commit bar under it.
//
// The sheet holds the departure question and the delete confirmation: an
// alert hung on the page under a sheet never shows.

import OSLog
import SwiftUI
import CoreData

struct StudentEditSheet: View {
    private static let logger = Logger.students

    let student: CDStudent
    /// Called once she has been deleted, so the page can close.
    let onDeleted: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator

    @State var draft: StudentProfileDraft
    /// The picker's stand-in when the child has no start date: saved only if
    /// the guide changes it. Committing it unchanged used to give every
    /// edited child a start date of the edit day, which later hid them from
    /// earlier days' attendance.
    private let placeholderStartDate: Date?
    /// The same stand-in for a child with no birthday. Saving it unchanged
    /// gave her today as a birthday: age 0, and a birthday badge on the
    /// wrong day every year.
    private let placeholderBirthday: Date?
    @State private var showDeleteAlert = false
    /// How often you meet her (schema 28), saved with the rest.
    @State private var meetingRhythm: MeetingRhythmChoice
    /// What a child being withdrawn or transferred is still planned for, held
    /// while the guide decides whether to take her off it. The alert presents
    /// it, and its binding clears only `showsDepartureAlert` (G1, #58).
    @State var pendingDeparture: PendingDeparture?
    @State var showsDepartureAlert = false

    private var repository: StudentRepository {
        StudentRepository(context: viewContext, saveCoordinator: saveCoordinator)
    }

    init(student: CDStudent, onDeleted: @escaping () -> Void) {
        self.student = student
        self.onDeleted = onDeleted
        let now = Date()
        placeholderBirthday = student.birthday == nil ? now : nil
        placeholderStartDate = student.dateStarted == nil ? now : nil
        _meetingRhythm = State(initialValue: MeetingRhythm.choice(for: student))
        _draft = State(initialValue: StudentProfileDraft(
            firstName: student.firstName,
            lastName: student.lastName,
            nickname: student.nickname ?? "",
            birthday: student.birthday ?? now,
            bornAfterSunset: student.bornAfterSunset,
            level: student.level,
            startDate: student.dateStarted ?? now,
            enrollmentStatus: student.enrollmentStatus,
            dateDeparted: student.dateWithdrawn
        ))
    }

    var body: some View {
        NavigationStack {
            StudentProfileForm(
                draft: $draft,
                hasBirthday: StudentDetailView.editedDate(draft.birthday, placeholder: placeholderBirthday) != nil,
                showsEnrollment: true
            ) {
                Section {
                    MeetingRhythmPicker(selection: $meetingRhythm, isNew: MeetingRhythm.isNew(student))
                } header: {
                    Text("Meetings")
                } footer: {
                    Text("How often you meet her. The roster and Today show when she is due.")
                }
                Section {
                    Button("Delete Student", role: .destructive) { showDeleteAlert = true }
                }
            }
            .sheetSizedToForm()
            .navigationTitle("Edit \(student.firstName)")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!draft.canSave)
                }
            }
        }
        .departurePlansAlert(
            isPresented: $showsDepartureAlert,
            departure: pendingDeparture,
            message: departureAlertMessage(for:),
            onRemove: { _ in
                pendingDeparture = nil
                commit(carryOutDeparture: true)
            },
            onKeep: {
                pendingDeparture = nil
                commit(carryOutDeparture: false)
            },
            onCancel: {
                pendingDeparture = nil
            }
        )
        .alert("Delete Student?", isPresented: $showDeleteAlert) {
            Button("Delete", role: .destructive, action: delete)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Their attendance, lessons, meetings, work and notes about only them are deleted too. "
                    + "Anything shared with other children stays for those children. This can't be undone."
            )
        }
    }

    private func save() {
        guard draft.canSave, let studentID = student.id else { return }
        // A departing child is still on lessons planned but not yet given, and
        // her year plan still pencils in more. Both are named at the point of
        // departure — see StudentDeparturePlans.
        if stageDepartureIfNeeded(for: studentID) { return }
        commit(carryOutDeparture: true)
    }

    /// Saves the edit. A departure's cascade (plans, year plan, groups, open
    /// work) runs in the repository unless the guide chose Keep Plans.
    private func commit(carryOutDeparture: Bool) {
        let first = draft.firstName.trimmed()
        let last = draft.lastName.trimmed()
        guard !first.isEmpty, !last.isEmpty, let studentID = student.id else { return }
        let nickname = draft.nickname.trimmed()
        repository.updateStudent(
            id: studentID,
            firstName: first,
            lastName: last,
            birthday: StudentDetailView.editedDate(draft.birthday, placeholder: placeholderBirthday),
            nickname: nickname,
            level: draft.level,
            dateStarted: StudentDetailView.editedDate(draft.startDate, placeholder: placeholderStartDate),
            enrollmentStatus: draft.enrollmentStatus,
            dateWithdrawn: .some(draft.dateDeparted),
            bornAfterSunset: draft.bornAfterSunset,
            meetingRhythm: meetingRhythm,
            carryOutDeparture: carryOutDeparture
        )
        _ = repository.save(reason: "Edit student details")
        dismiss()
    }

    private func delete() {
        do {
            guard let studentID = student.id else { return }
            try repository.deleteStudent(id: studentID)
        } catch {
            Self.logger.warning("Failed to delete student: \(error)")
            ToastService.shared.showError(
                "Couldn't delete \(StudentFormatter.displayName(for: student)). Nothing was changed. Try again."
            )
            return
        }
        onDeleted()
        dismiss()
    }
}
