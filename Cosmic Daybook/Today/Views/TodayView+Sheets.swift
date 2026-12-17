import SwiftUI
import CoreData

// MARK: - Sheet Types

extension TodayView {

    /// The sheets Today opens the same way on both platforms. The work,
    /// presentation, note, meeting, and todo selections keep their own state:
    /// on iOS each is a sheet, on macOS the same value opens a window (or,
    /// for a todo, the inspector).
    enum ActiveSheet: Identifiable {
        case quickNote(studentIDs: Set<UUID>?)
        /// The quick note on a lesson given today (a row's Quick Note…): a sheet on the
        /// iPad and iPhone; the Mac opens its Quick Note window instead.
        case lessonQuickNote(presentationID: UUID)
        /// A new to-do, starting on the day Today lists (`TodayTodoDay.newTodoDate`,
        /// bug hunt 2026-11-03 #54).
        case newTodo(defaultDate: Date)
        /// Given on a lesson row: the one Given sheet (`GivenSheet`), for
        /// any planned lesson. Opened here, not from the row, so a reload
        /// that redraws the list doesn't close it.
        case given(UpNextGiven)
        /// Not ready… or Not today… on a row with an Up next pick.
        case takeOff(UpNextTakeOff)
        /// "Before you go": the end-of-day sweep (`LessonSweepSheet`).
        case sweep
        /// Given… from the sweep (someone was absent): the Given sheet set to
        /// the plan's day, back to the sweep after it.
        case sweepGiven(UpNextGiven)
        /// The This week sheet (the Jewish school add-on), on the week of
        /// `date`, or straight on its Parsha year map.
        case thisWeek(date: Date, opensYearMap: Bool)
        /// Up next's Week grid, Plan a lesson and Mark ready: from the +
        /// menu and the Needs you card's buttons (the strip that held them
        /// is gone, plan "Today in two halves").
        case upNextGrid
        case upNextPlanLesson
        case upNextMarkReady
        /// Add › Event: a line on the school calendar for the day Today shows.
        case addEvent(day: Date)
        /// Add › Meeting: a child and a day.
        case addMeeting(day: Date)
        /// A meeting row's Change time… and Move to another day… (plan
        /// "Meetings at times").
        case changeMeeting(id: UUID)
        /// Wrap Up with no school day to wrap up: "Ready for <day>" alone.
        case readyForNext
        /// A Completed Meetings row: the saved meeting, with Edit.
        case meetingRecord(id: UUID)

        var id: String {
            switch self {
            case .quickNote: return "quickNote"
            case .lessonQuickNote(let id): return "lessonQuickNote-\(id.uuidString)"
            case .newTodo: return "newTodo"
            case .given(let given): return "given-\(given.id)"
            case .takeOff(let request): return "takeOff-\(request.id)"
            case .sweep: return "sweep"
            case .sweepGiven(let given): return "sweepGiven-\(given.id)"
            case .thisWeek: return "thisWeek"
            case .upNextGrid: return "upNextGrid"
            case .upNextPlanLesson: return "upNextPlanLesson"
            case .upNextMarkReady: return "upNextMarkReady"
            case .addEvent: return "addEvent"
            case .addMeeting: return "addMeeting"
            case .changeMeeting(let id): return "changeMeeting-\(id.uuidString)"
            case .readyForNext: return "readyForNext"
            case .meetingRecord(let id): return "meetingRecord-\(id.uuidString)"
            }
        }
    }
}

// MARK: - Sheets Modifier
// Bundles all of TodayView's sheet presentations into a single ViewModifier so
// the body's modifier chain stays short enough for the type checker.
struct TodayViewSheets: ViewModifier {
    @Binding var selectedWorkID: UUID?
    @Binding var selectedLessonAssignment: CDLessonAssignment?
    @Binding var activeSheet: TodayView.ActiveSheet?
    @Binding var selectedTodoItem: CDTodoItem?
    @Binding var noteBeingEdited: CDNote?
    @Binding var selectedMeetingStudentID: UUID?
    @Binding var selectedMeetingID: UUID?
    let viewContext: NSManagedObjectContext
    /// Up next, for the record and take-off sheets.
    let upNext: UpNextTodayModel
    let onReload: () -> Void
    /// Shows a line after the record sheet's Done.
    let onToast: (String) -> Void
    /// A child's name, for the sweep.
    let name: (UUID) -> String
    /// Given… on a sweep row: opens `.sweepGiven`.
    let onSweepGiven: (LessonSweep.Row) -> Void

    @Environment(\.windowCreateRequests) private var windowCreateRequests

    /// Wrap Up from the File menu.
    let onWrapUp: () -> Void
    /// File › Done for the Morning / Done for the Day.
    let onDoneFor: (TodayDoneFor.Kind) -> Void

    /// A `cosmicdaybook://sweep` link (the 3:45 chat) asked this window for
    /// Before you go; File › Wrap Up asked for the wrap-up.
    private func openSweepIfAsked() {
        if windowCreateRequests?.consumeSweep() == true { activeSheet = .sweep }
        if windowCreateRequests?.consumeWrapUp() == true { onWrapUp() }
        if let kind = windowCreateRequests?.consumeDoneFor() { onDoneFor(kind) }
    }

    func body(content: Content) -> some View {
        content
            #if os(iOS)
            .sheet(id: $selectedWorkID) { id in
                WorkDetailView(workID: id) {
                    selectedWorkID = nil
                    onReload()
                }
            }
            #endif
            #if os(iOS)
                .sheet(item: $selectedLessonAssignment) { la in
                    lessonAssignmentSheet(la)
                }
            #endif
            .sheet(item: $activeSheet) { sheet in
                sheetContent(for: sheet)
            }
            .onAppear { openSweepIfAsked() }
            .onChange(of: windowCreateRequests?.pending) { openSweepIfAsked() }
#if os(iOS)
            .sheet(item: $selectedTodoItem) { todo in
                editTodoSheet(todo)
            }
#endif
            #if os(iOS)
            .sheet(item: $noteBeingEdited) { note in
                noteEditSheet(note)
            }
            #endif
            #if os(iOS)
            .sheet(id: $selectedMeetingStudentID) { studentID in
                meetingSessionSheet(studentID)
            }
            #endif
    }

    @ViewBuilder
    private func sheetContent(for sheet: TodayView.ActiveSheet) -> some View {
        switch sheet {
        case .quickNote(let studentIDs):
            quickNoteSheetContent(studentIDs: studentIDs)
        case .lessonQuickNote(let presentationID):
            LessonQuickNoteSheet(presentationID: presentationID) {
                activeSheet = nil
                onReload()
            }
        case .newTodo(let defaultDate):
            newTodoSheet(defaultDate: defaultDate)
        case .given(let given):
            GivenSheet(model: upNext, given: given) { line in
                activeSheet = nil
                onReload()
                if let line { onToast(line) }
            }
        case .takeOff(let request):
            UpNextTakeOffSheet(model: upNext, request: request) {
                activeSheet = nil
                onReload()
            }
        case .sweep, .sweepGiven:
            sweepSheetContent(for: sheet)
        case .thisWeek(let date, let opensYearMap):
            ThisWeekSheet(startingDate: date, opensYearMap: opensYearMap)
        case .upNextGrid, .upNextPlanLesson, .upNextMarkReady:
            upNextSheetContent(for: sheet)
        case .addEvent(let day):
            AddEventSheet(startDay: day) { onReload() }
        case .addMeeting(let day):
            AddMeetingSheet(startDay: day, list: upNext.lastRunningList) {
                activeSheet = nil
                onReload()
            }
        case .changeMeeting(let id):
            AddMeetingSheet(meetingID: id, list: upNext.lastRunningList) {
                activeSheet = nil
                onReload()
            }
        case .readyForNext:
            ReadyForTomorrowSheet { activeSheet = nil }
        case .meetingRecord(let id):
            if let meeting = viewContext.object(CDStudentMeeting.self, id: id) {
                MeetingDetailSheet(meeting: meeting, onSaved: onReload)
            }
        }
    }

    /// Up next's three sheets. Each closes back to Today and reloads it.
    @ViewBuilder
    private func upNextSheetContent(for sheet: TodayView.ActiveSheet) -> some View {
        let close = {
            activeSheet = nil
            onReload()
        }
        switch sheet {
        case .upNextPlanLesson: UpNextPlanLessonSheet(model: upNext, onClose: close)
        case .upNextMarkReady: UpNextMarkReadySheet(model: upNext, onClose: close)
        default: UpNextWeekGridView(model: upNext, onClose: close)
        }
    }

    /// "Before you go" and its Given sheet, back to the sweep after it.
    @ViewBuilder
    private func sweepSheetContent(for sheet: TodayView.ActiveSheet) -> some View {
        if case .sweepGiven(let given) = sheet {
            GivenSheet(model: upNext, given: given) { line in
                activeSheet = .sweep
                onReload()
                if let line { onToast(line) }
            }
        } else {
            LessonSweepSheet(today: Date(), name: name, onGiven: onSweepGiven) { line in
                activeSheet = nil
                onReload()
                if let line { onToast(line) }
            }
        }
    }

    private func lessonAssignmentSheet(_ la: CDLessonAssignment) -> some View {
        PresentationDetailView(lessonAssignment: la) {
            selectedLessonAssignment = nil
        }
#if os(macOS)
        .frame(minWidth: 720, minHeight: 640)
        .presentationSizingFitted()
#else
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
#endif
    }

    @ViewBuilder
    private func quickNoteSheetContent(studentIDs: Set<UUID>?) -> some View {
        if let preselected = studentIDs {
            QuickNoteSheet(initialStudentIDs: preselected)
        } else {
            QuickNoteSheet()
        }
    }

#if os(iOS)
    private func editTodoSheet(_ todo: CDTodoItem) -> some View {
        NavigationStack {
            EditTodoForm(todo: todo) { selectedTodoItem = nil }
                .navigationTitle("Edit To-do")
                .inlineNavigationTitle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") {
                            selectedTodoItem = nil
                        }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
#endif

    /// `defaultDate` is the When date the new to-do starts with, so it shows
    /// on Today.
    private func newTodoSheet(defaultDate: Date) -> some View {
        NavigationStack {
            NewTodoForm(initialScheduledDate: defaultDate)
                .navigationTitle("New To-do")
                .inlineNavigationTitle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            activeSheet = nil
                        }
                    }
                }
        }
        // Wide enough for the fields and the row of children (it opened narrow on the Mac).
        .sheetSizing(.medium)
    }

    private func noteEditSheet(_ note: CDNote) -> some View {
        NoteEditSheet(note: note) {
            onReload()
        }
#if os(macOS)
        .frame(minWidth: 520, minHeight: 420)
        .presentationSizingFitted()
#else
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
#endif
    }

    private func meetingSessionSheet(_ studentID: UUID) -> some View {
        ScheduledMeetingSessionSheet(studentID: studentID) {
            if let meetingID = selectedMeetingID {
                MeetingScheduler.clearMeeting(id: meetingID, completedFor: studentID, context: viewContext)
            }
            selectedMeetingStudentID = nil
            selectedMeetingID = nil
            onReload()
        }
#if os(macOS)
        .frame(minWidth: 860, minHeight: 640)
        .presentationSizingFitted()
#else
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
#endif
    }
}
