import SwiftUI
import CoreData

/// Add Student: the same grouped form as the student page's Edit
/// (`StudentProfileForm`), in a sheet that sizes itself to the form.
struct AddStudentView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var managedObjectContext
    @Environment(SaveCoordinator.self) private var saveCoordinator

    /// A new child starts in Upper (`StudentProfileDraft.level`).
    @State private var draft = StudentProfileDraft()

    private var repository: StudentRepository {
        StudentRepository(context: managedObjectContext, saveCoordinator: saveCoordinator)
    }

    var body: some View {
        NavigationStack {
            StudentProfileForm(draft: $draft)
                .sheetSizedToForm()
                .navigationTitle("Add Student")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add", action: add)
                            .keyboardShortcut(.defaultAction)
                            .disabled(draft.firstName.isEmpty || draft.lastName.isEmpty)
                    }
                }
        }
        .saveErrorAlert()
    }

    private func add() {
        repository.createStudent(
            firstName: draft.firstName,
            lastName: draft.lastName,
            birthday: draft.birthday,
            nickname: draft.nickname.isEmpty ? nil : draft.nickname,
            level: draft.level,
            dateStarted: draft.startDate,
            bornAfterSunset: draft.bornAfterSunset
        )
        if repository.save(reason: "Adding student") {
            dismiss()
        }
    }
}
