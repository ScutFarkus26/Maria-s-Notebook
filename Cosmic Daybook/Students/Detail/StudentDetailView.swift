// StudentDetailView.swift
// A child's page (students essentials 2026-12-03): one header
// (`StudentPageHeader`) over three tabs, Overview, Learning and Notes.

import Combine
import OSLog
import SwiftUI
import CoreData

struct StudentDetailView: View {
    private static let logger = Logger.students

    // MARK: - Inputs
    let student: CDStudent
    /// True when shown inside the students split view detail column
    /// (no sheet sizing; a delete clears the selection via onDone).
    var isInline: Bool = false
    var onDone: (() -> Void)?

    // MARK: - Environment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator
    @Environment(\.isSampleClassroom) private var isSampleClassroom
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif

    // MARK: - State
    @State private var vm: StudentDetailViewModel
    @State private var summary = StudentOverviewSummary()

    // The stored key is retained so existing installations migrate cleanly.
    // Its old tab values are translated into the three tabs.
    @AppStorage(UserDefaultsKeys.studentDetailViewActiveTab)
    private var selectedSectionRaw = StudentWorkspaceSection.overview.rawValue
    /// What Notes shows; opens where an old stored Meetings or Developmental
    /// Traits tab pointed.
    @State private var notesMode: StudentNotesWorkspace.Mode = StudentWorkspaceSection.notesMode(
        storedValue: UserDefaults.standard.string(forKey: UserDefaultsKeys.studentDetailViewActiveTab) ?? ""
    )

    @State private var selectedWorkID: UUID?
    @State private var workCache: [CDWorkModel] = []
    /// The lessons her open work comes from, for the work cards' names.
    @State private var workLessons: [UUID: CDLesson] = [:]
    @State var activeSheet: ActiveSheet?
    /// The Give a lesson draft last shown, checked when its sheet closes.
    @State private var lastLessonDraftID: UUID?
    /// A reload waiting to run, so a burst of changes (a save touching
    /// several kinds of record, a sync) runs the Up next line once.
    @State private var pendingReload: Task<Void, Never>?

    private var selectedSection: StudentWorkspaceSection {
        StudentWorkspaceSection.migrating(storedValue: selectedSectionRaw)
    }

    private var selectedSectionBinding: Binding<StudentWorkspaceSection> {
        Binding(
            get: { selectedSection },
            set: { selectedSectionRaw = $0.rawValue }
        )
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch selectedSection {
        case .overview:
            StudentOverviewTab(
                student: student,
                summary: summary,
                workCache: $workCache,
                selectedWorkID: $selectedWorkID,
                lessonsByID: workLessons,
                onWorkChanged: { refreshWorkCache() },
                onNotReady: notReadyAction,
                onMeetNow: startMeeting
            )
        case .learning:
            StudentLearningTab(
                student: student,
                upNextLessonID: vm.upNext.flatMap { $0.isUpNextPick ? $0.lessonID : nil },
                model: vm.learning
            )
        case .notes:
            StudentNotesWorkspace(student: student, mode: $notesMode)
        }
    }

    private func fetchWorkForStudent() -> [CDWorkModel] {
        vm.fetchWorkModelsForStudent(viewContext: viewContext)
    }

    /// One reload for whatever arrives in the next moment.
    private func scheduleReload() {
        guard pendingReload == nil else { return }
        pendingReload = Task {
            try? await Task.sleep(for: .milliseconds(50))
            pendingReload = nil
            reload()
        }
    }

    /// After a note or an attendance mark: only the parts of the Overview
    /// they move. Her own mark for today feeds the Up next line (an absent
    /// child isn't picked), so a change to it reads her next lesson again;
    /// any other mark, the class's included, leaves the line alone.
    private func refreshNotesAndAttendance() {
        let before = summary.todayStatus
        summary = StudentOverviewLoader.refreshingNotesAndAttendance(summary, student: student, in: viewContext)
        if summary.todayStatus != before { scheduleReload() }
    }

    /// Her plans and next lesson, then the Overview built on them.
    private func reload() {
        vm.loadData(viewContext: viewContext, readsUpNext: !isSampleClassroom)
        summary = StudentOverviewLoader.load(
            student: student,
            plans: .init(
                upNext: vm.upNext,
                openPlans: vm.nextLessonsForStudent,
                plannedLessons: vm.lessonsByID,
                readsUpNext: !isSampleClassroom
            ),
            in: viewContext
        )
    }

    /// After Edit's Delete: the page closes.
    func handleDeleted() {
        if let onDone { onDone() } else { dismiss() }
    }

    private func startMeeting() {
        guard let studentID = student.id else { return }
        #if os(macOS)
        openWindow(
            id: "MeetingSessionWindow",
            value: MeetingSessionWindowPayload(studentID: studentID, scheduledMeetingID: nil)
        )
        #else
        activeSheet = .meetingSession
        #endif
    }

    private func openDocuments() {
        guard let studentID = student.id else { return }
        #if os(macOS)
        openWindow(id: "StudentDocumentsWindow", value: studentID)
        #else
        activeSheet = .documents
        #endif
    }

    private func giveLesson() {
        guard let studentID = student.id,
              let draftID = StudentLessonDraft.start(
                for: studentID, in: viewContext, saveCoordinator: saveCoordinator
              ) else { return }
        lastLessonDraftID = draftID
        activeSheet = .lessonDraft(draftID)
    }

    /// The Give a lesson draft closed before a lesson was picked is removed.
    private func sheetClosed() {
        guard let draftID = lastLessonDraftID else { return }
        lastLessonDraftID = nil
        StudentLessonDraft.discardIfEmpty(draftID, in: viewContext, saveCoordinator: saveCoordinator)
    }

    /// Not ready on the Up next card: takes her off today's pick the way
    /// Today's Up next card does (`UpNextTodayModel.takeOff`), so she is first
    /// in line for it next time.
    private func markNotReady() {
        guard let next = summary.upNext, next.isTodaysPick else { return }
        switch vm.markNotReady(lessonID: next.lessonID, viewContext: viewContext) {
        case .done(let message):
            if let message { ToastService.shared.showSuccess(message) }
        case .notFound:
            ToastService.shared.showError("Couldn't find this lesson in today's Up next. Try again from Today.")
            return
        case .saveFailed:
            Self.logger.warning("Not ready from the student page failed to save")
            ToastService.shared.showError("Couldn't save the change. Try again.")
        }
        scheduleReload()
    }

    /// Give a lesson, for a child still in the class.
    private var giveLessonAction: (() -> Void)? {
        guard student.isEnrolled else { return nil }
        return { giveLesson() }
    }

    /// Not ready, outside the Sample Class (its marks would land in the
    /// real notebook's ledger) and for a child still in the class.
    private var notReadyAction: (() -> Void)? {
        guard !isSampleClassroom, student.isEnrolled else { return nil }
        return { markNotReady() }
    }

    private var header: some View {
        StudentPageHeader(
            student: student,
            todayStatus: summary.todayStatus,
            onLogObservation: { activeSheet = .quickNote },
            onGiveLesson: giveLessonAction,
            onEdit: { activeSheet = .edit },
            onStartMeeting: startMeeting,
            onOpenDocuments: openDocuments
        )
    }

    var body: some View {
        sizedContent
        // Handoff: the same student on the guide's other devices. Not a
        // Sample Class child, who isn't on them and opened "not found" there
        // (bug hunt 2026-10-17, #38).
        .userActivity(Handoff.ActivityType.student, element: isSampleClassroom ? nil : student.id) { id, activity in
            Handoff.describeStudent(activity, id: id, name: StudentFormatter.displayName(for: student))
        }
#if os(iOS)
        .sheet(isPresented: Binding(
            get: { selectedWorkID != nil },
            set: { if !$0 { selectedWorkID = nil } }
        ), onDismiss: refreshWorkCache) {
            if let workID = selectedWorkID,
               let workModel = viewContext.resolveWorkModel(from: workID) {
                WorkDetailView(workID: workModel.id ?? UUID()) {
                    selectedWorkID = nil
                }
                .studentDetailSheetSizing()
            } else if selectedWorkID != nil {
                ContentUnavailableView("Work not found", systemImage: "exclamationmark.triangle")
            }
        }
#endif
        .sheet(item: $activeSheet, onDismiss: sheetClosed) { sheet in
            sheetContent(for: sheet)
        }
        .task {
            reload()
            refreshWorkCache()
        }
        // The Overview follows changes made anywhere: the work sheet, another
        // window, a sync. Its lists reloaded only when the page's own lists
        // changed, which only the page's own reload did (bug hunt 2026-11-03 #25).
        // A lesson planned, given or changed reads her next lesson again (the
        // class's Up next line); a note or an attendance mark reads only the
        // parts it moves (student page speed, 2026-12-10).
        // A change to the child herself (level, status, leaving date) reads
        // everything again, as before the speed work.
        .onPresentationDataChangeWhenVisible(
            of: ["LessonAssignment", "LessonPresentation", "Lesson", "Student"],
            in: viewContext, catchUpOnAppear: false
        ) {
            scheduleReload()
        }
        .onPresentationDataChangeWhenVisible(
            of: ["AttendanceRecord"], in: viewContext, catchUpOnAppear: false
        ) {
            refreshNotesAndAttendance()
        }
        // Notes aren't among the entities the presentation-change watcher
        // follows (its Debug check stops the app on one that isn't), so the
        // page hears its own context's note edits directly.
        .onReceive(Self.noteChanges(in: viewContext)) { refreshNotesAndAttendance() }
        // Learning is kept across tab switches; a change while it's away
        // marks it to read again on its next visit.
        .onPresentationDataChange(of: StudentLearningTab.inputEntities, in: viewContext) { _ in
            if selectedSection != .learning { vm.learning.markStale() }
        }
        .onPresentationDataChangeWhenVisible(
            of: ["WorkModel", "WorkParticipantEntity"], in: viewContext, catchUpOnAppear: false
        ) {
            refreshWorkCache()
        }
        .onCalendarDayChange {
            reload()
            vm.learning.markStale()
        }
        #if os(macOS)
        .onChange(of: selectedWorkID) { _, workID in
            guard let workID else { return }
            openWindow(id: "WorkDetailWindow", value: workID)
            selectedWorkID = nil
        }
        #endif
    }

    @ViewBuilder
    private var sizedContent: some View {
        if isInline { mainContent } else { mainContent.studentDetailMainSizing() }
    }

    @ViewBuilder
    private var mainContent: some View {
        VStack(spacing: 0) {
            header

            StudentWorkspaceSectionPicker(selectedSection: selectedSectionBinding)
                .frame(maxWidth: 420)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 14)
                .padding(.bottom, 8)

            Divider().padding(.top, 4)

            if selectedSection == .overview {
                ScrollView {
                    sectionContent
                        .padding(.horizontal, 24)
                        .padding(.bottom, 24)
                }
            } else {
                sectionContent
            }
        }
    }

    init(student: CDStudent, isInline: Bool = false, onDone: (() -> Void)? = nil) {
        self.student = student
        self.isInline = isInline
        self.onDone = onDone
        vm = StudentDetailViewModel(student: student)
    }
}

private extension StudentDetailView {
    /// Working On again from the store: after a change anywhere, and when the work
    /// sheet closes (closing a row there used to leave it listed).
    func refreshWorkCache() {
        workCache = fetchWorkForStudent()
        workLessons = vm.lessonsForWork(workCache, viewContext: viewContext)
    }
}

extension StudentDetailView {
    /// Edits to notes (or who a note is about) on `context`, which the
    /// presentation-change watcher doesn't follow.
    static func noteChanges(in context: NSManagedObjectContext) -> AnyPublisher<Void, Never> {
        NotificationCenter.default
            .publisher(for: .NSManagedObjectContextObjectsDidChange, object: context)
            .filter { @Sendable note in
                !ManagedObjectChangeScope.touched(["Note", "NoteStudentLink"], in: note.userInfo).isEmpty
            }
            .map { @Sendable _ in () }
            .eraseToAnyPublisher()
    }
}
