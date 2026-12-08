// StudentDetailView.swift
// A child's page (students essentials 2026-12-03): one header
// (`StudentPageHeader`) over three tabs, Overview, Learning and Notes.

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
                onNotReady: notReadyAction
            )
        case .learning:
            StudentLearningTab(
                student: student,
                upNextLessonID: vm.upNext.flatMap { $0.isUpNextPick ? $0.lessonID : nil }
            )
        case .notes:
            StudentNotesWorkspace(student: student, mode: $notesMode)
        }
    }

    private func fetchWorkForStudent() -> [CDWorkModel] {
        vm.fetchWorkModelsForStudent(viewContext: viewContext)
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
        guard let studentID = student.id, let next = summary.upNext, next.isTodaysPick else { return }
        let line = UpNextTodayModel()
        // The Sample Class's own line, as on its Today (picks on every device).
        if UpNextLedger.isSampleClass(viewContext) { line.useSampleClass() }
        line.refresh(context: viewContext)
        let card = line.cards.first { card in
            UUID(uuidString: card.pick.lessonID) == next.lessonID
                && card.children.contains { UUID(uuidString: $0.id) == studentID }
        }
        guard let card else {
            ToastService.shared.showError("Couldn't find this lesson in today's Up next. Try again from Today.")
            return
        }
        do {
            try line.takeOff([studentID.uuidString], from: card, notReady: true, context: viewContext)
            if let message = line.message { ToastService.shared.showSuccess(message) }
        } catch {
            Self.logger.warning("Not ready from the student page failed: \(error)")
            ToastService.shared.showError("Couldn't save the change. Try again.")
        }
        reload()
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
        .onPresentationDataChangeWhenVisible(
            of: ["LessonAssignment", "LessonPresentation", "Note", "AttendanceRecord", "Student"],
            in: viewContext, catchUpOnAppear: false
        ) {
            reload()
        }
        .onPresentationDataChangeWhenVisible(
            of: ["WorkModel", "WorkParticipantEntity"], in: viewContext, catchUpOnAppear: false
        ) {
            refreshWorkCache()
        }
        .onCalendarDayChange { reload() }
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
