import SwiftUI

// MARK: - Sheet Types & Content

extension StudentDetailView {

    /// The one sheet the page can show at a time. The work selection (a sheet
    /// on iOS, a window on macOS) keeps its own state.
    enum ActiveSheet: Identifiable {
        case quickNote
        case edit
        /// Give a lesson: the new draft presentation with her on it.
        case lessonDraft(UUID)
        #if os(iOS)
        case documents
        case meetingSession
        #endif

        var id: String {
            switch self {
            case .quickNote: return "quickNote"
            case .edit: return "edit"
            case .lessonDraft(let id): return "lesson-\(id)"
            #if os(iOS)
            case .documents: return "documents"
            case .meetingSession: return "meetingSession"
            #endif
            }
        }
    }

    @ViewBuilder
    func sheetContent(for sheet: ActiveSheet) -> some View {
        switch sheet {
        case .quickNote:
            QuickNoteSheet(initialStudentID: student.id)
        case .edit:
            StudentEditSheet(student: student, onDeleted: handleDeleted)
        case .lessonDraft(let draftID):
            PresentationDraftSheet(id: draftID) { activeSheet = nil }
                .largeSheetSizing()
        #if os(iOS)
        case .documents:
            NavigationStack {
                StudentFilesTab(student: student)
                    .navigationTitle("Documents")
            }
        case .meetingSession:
            if let studentID = student.id {
                // The sheet has no Done button, so Complete closes it.
                ScheduledMeetingSessionSheet(studentID: studentID) { activeSheet = nil }
            }
        #endif
        }
    }
}
