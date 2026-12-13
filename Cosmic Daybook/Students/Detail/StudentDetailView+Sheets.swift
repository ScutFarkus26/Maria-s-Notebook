import SwiftUI

// MARK: - Sheet Types & Content

extension StudentDetailView {

    /// The one sheet the page can show at a time. The work selection (a sheet
    /// on iOS, a window on macOS) keeps its own state.
    enum ActiveSheet: Identifiable {
        case quickNote
        case edit
        /// Give a lesson: her next lessons first, or a search.
        case giveLesson
        /// The same sheet, set to plan the lesson for a day.
        case planLesson
        #if os(iOS)
        case documents
        case meetingSession
        #endif

        var id: String {
            switch self {
            case .quickNote: return "quickNote"
            case .edit: return "edit"
            case .giveLesson: return "giveLesson"
            case .planLesson: return "planLesson"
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
        case .giveLesson:
            GiveLessonSheet(student: student) { activeSheet = nil }
        case .planLesson:
            GiveLessonSheet(student: student, plansForADay: true) { activeSheet = nil }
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
