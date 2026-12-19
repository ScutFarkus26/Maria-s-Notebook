// WorksAgendaView.swift
// Shared Lessons & Work workspace for the full presentation-to-practice cycle.
//
// Helpers live in:
// - WorksAgendaView+DataHelpers.swift  (cache loading, filtering, display helpers)
// - WorksAgendaView+Actions.swift      (calendar navigation, work item actions)

import Combine
import CoreData
import OSLog
import SwiftUI
#if os(macOS)
import AppKit
import UniformTypeIdentifiers
import PDFKit
#endif

struct WorksAgendaView: View {
    static let logger = Logger.work

    /// Set when the workspace is shown as one half on its own — the sidebar's
    /// Work row (2026-12-11) opens the Work half with no picker, under its
    /// own title, and leaves Lessons & Work's routes to Lessons & Work.
    let pinnedKind: WorkspaceKind?

    init(pinnedKind: WorkspaceKind? = nil) {
        self.pinnedKind = pinnedKind
    }

    /// The screen's title: the pinned half's name, else the workspace's.
    var screenTitle: String { pinnedKind?.title ?? "Lessons & Work" }

    @Environment(\.managedObjectContext) var viewContext
    @Environment(\.calendar) var calendar
    @Environment(\.appRouter) var appRouter
    /// This window's Go › Lessons & Work lens; the router's is for callers
    /// with no window.
    @Environment(\.windowSectionRequests) var windowSectionRequests
    @Environment(\.quickCaptureActions) var quickCapture
    @Environment(\.dependencies) var dependencies
    @Environment(SaveCoordinator.self) var saveCoordinator
    @Environment(RestoreCoordinator.self) private var restoreCoordinator
    #if os(macOS)
    @Environment(\.openWindow) var openWindow
    #endif

    // Prefetch the relationships that get read for every row: the scheduled
    // check-ins and the notes behind last-meaningful-touch, which
    // `LessonsAndWorkTriage` needs, and the participants, which decide whose
    // work an item is for the column and its child filter. Without this,
    // triaging a classroom's worth of open work faults them one row at a time —
    // the same N+1 that `WorksLogView` already prefetches away.
    @FetchRequest(fetchRequest: {
        let request = CDFetchRequest(CDWorkModel.self)
        request.sortDescriptors = [NSSortDescriptor(keyPath: \CDWorkModel.createdAt, ascending: false)]
        request.predicate = WorkStatus.openPredicate
        request.relationshipKeyPathsForPrefetching = ["checkIns", "unifiedNotes", "participants"]
        return request
    }())
    var openWork: FetchedResults<CDWorkModel>

    // PERF: Use lightweight count-based change detection instead of loading full tables.
    @State var lessonChangeToken: Int = 0
    @State var studentChangeToken: Int = 0

    // Lazy-loaded caches (only populated when needed)
    @State var lessonsByIDCache: [UUID: CDLesson] = [:]
    @State var studentsByIDCache: [UUID: CDStudent] = [:]
    /// School days since the guide last touched anything of each child's, and
    /// by its keys, who has anything open at all. Built on the same debounced
    /// path as `partition`, never in a `body` pass: it walks every open item's
    /// check-ins and notes and then counts school days.
    @State var quietDaysByStudent: [UUID: Int] = [:]
    /// Each open item's age in school days since it was last touched — the
    /// number its card shows — built with `quietDaysByStudent` so the printed
    /// sheet can say the same.
    @State var workAgeByID: [UUID: Int] = [:]
    /// The child the Work half's column is narrowing the grid to.
    @State var workStudentFilter: UUID?
    /// Whose each open row is, read per linked group, for the column and its
    /// child filter. Built with `partition`, on the same debounced path: it
    /// fetches every row on the open work's lessons.
    @State var workOwnership = WorkOwnership.Reader(rows: [])

    /// Every record on screen, triaged once. The Attention list reads it, the
    /// card badges read it, and the picker's counts will. Rebuilt on the same
    /// debounced path as the caches below — never in a `body` pass, because
    /// placing one work item walks its check-ins and notes and then counts
    /// school days.
    @State var partition = LessonsAndWorkPartition()
    /// When `partition` was last built. Triage counts school days from today,
    /// so the first save after the day turns refreshes it even when that save
    /// touched nothing the partition reads.
    @State var partitionBuiltAt: Date = .distantPast
    /// What the Before a Lesson pill lists, built with `partition`.
    @State var beforeLesson = BeforeLessonWork()

    @AppStorage(UserDefaultsKeys.workAgendaHideScheduled) var hideScheduled: Bool = false
    @AppStorage(UserDefaultsKeys.workAgendaVisibleKinds)
    var visibleKindsRaw: String = WorkKind.allCases.map(\.rawValue).joined(separator: ",")
    /// Which half of the workspace is showing. Same storage key as the old
    /// state-first picker, so a scene saved under it migrates through
    /// `WorkspaceKind.resolved` rather than snapping back to a default.
    @SceneStorage("LessonsAndWork.scope")
    var workspaceKindRaw: String = WorkspaceKind.presentations.rawValue
    /// Which state pill the Work half is filtered by.
    @SceneStorage("LessonsAndWork.workChip")
    var workChipRaw: String = WorkFilterChip.needsChecking.rawValue
    /// Each half's live list or its History (`WorkspaceList`), remembered
    /// per half and per window like the half itself.
    @SceneStorage("LessonsAndWork.presentationsList")
    var presentationsListRaw: String = WorkspaceList.open.rawValue
    @SceneStorage("LessonsAndWork.workList")
    var workListRaw: String = WorkspaceList.open.rawValue

    var visibleKinds: Binding<Set<WorkKind>> {
        Binding(
            get: {
                let parsed = visibleKindsRaw
                    .split(separator: ",")
                    .compactMap { WorkKind(rawValue: String($0)) }
                let set = Set(parsed)
                return set.isEmpty ? Set(WorkKind.allCases) : set
            },
            set: { newValue in
                let safe = newValue.isEmpty ? Set(WorkKind.allCases) : newValue
                visibleKindsRaw = WorkKind.allCases
                    .filter { safe.contains($0) }
                    .map(\.rawValue)
                    .joined(separator: ",")
            }
        )
    }

    @State var sortMode: WorkAgendaSortMode = .student
    @State var searchText: String = ""
    @State var debouncedSearchText: String = ""
    @State var searchDebounceTask: Task<Void, Never>?
    /// Command-click selections, one per half so switching sides does not
    /// silently carry a selection of presentations into a bulk work action.
    @State var presentationSelection = WorkspaceMultiSelection()
    @State var workSelection = WorkspaceMultiSelection()
    @AppStorage(UserDefaultsKeys.workAgendaCalendarExpanded) var isCalendarExpanded: Bool = true
    @AppStorage(UserDefaultsKeys.workAgendaCalendarFraction) var calendarFraction: Double = 0.42
    /// The share while a drag is in flight, so the pane tracks the finger
    /// without writing to storage on every frame.
    @State var liveCalendarFraction: Double?
    @State var calendarResizeStartFraction: Double?

    @State var selected: SelectionToken?
    @State var selectedLessonAssignment: CDLessonAssignment?
    @State var focusedPresentationID: UUID?
    @State var focusedWorkID: UUID?

    struct SelectionToken: Identifiable, Equatable { let id: UUID; let workID: UUID }

    // MEMORY OPTIMIZATION: Load lessons and students on-demand based on contracts
    var lessonsByID: [UUID: CDLesson] { lessonsByIDCache }
    var studentsByID: [UUID: CDStudent] { studentsByIDCache }

    var workspaceKind: WorkspaceKind {
        pinnedKind ?? WorkspaceKind.resolved(rawValue: workspaceKindRaw)
    }

    var workspaceKindBinding: Binding<WorkspaceKind> {
        Binding(
            get: { workspaceKind },
            set: { newValue in
                workspaceKindRaw = newValue.rawValue
                focusedPresentationID = nil
                focusedWorkID = nil
            }
        )
    }

    var workChip: WorkFilterChip {
        WorkFilterChip.resolved(rawValue: workChipRaw)
    }

    var workChipBinding: Binding<WorkFilterChip> {
        Binding(
            get: { workChip },
            set: { workChipRaw = $0.rawValue }
        )
    }

    /// Combined trigger for data reload — changes when any relevant data changes
    private var dataReloadTrigger: Int {
        var hasher = Hasher()
        hasher.combine(openWork.count)
        hasher.combine(lessonChangeToken)
        hasher.combine(studentChangeToken)
        return hasher.finalize()
    }

    var body: some View {
        Group {
            if restoreCoordinator.isRestoring {
                VStack(spacing: 16) {
                    ProgressView().controlSize(.large)
                    Text("Restoring your backup…")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                workspaceContent
                .navigationTitle(screenTitle)
                #if os(macOS)
                .searchable(text: $searchText, placement: .toolbar, prompt: searchPrompt)
                .toolbar { lessonsAndWorkToolbarContent }
                #endif
                .sheet(
                    item: $selected,
                    onDismiss: { selected = nil },
                    content: { token in sheetContent(for: token) }
                )
                #if os(iOS)
                .sheet(item: $selectedLessonAssignment) { assignment in
                    PresentationDetailView(lessonAssignment: assignment) {
                        selectedLessonAssignment = nil
                    }
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                }
                #endif
            }
        }
        .onAppear {
            refreshChangeTokens()
            loadLessonsAndStudentsIfNeeded()
            consumeWorkspaceRequestIfNeeded()
        }
        .onChange(of: dataReloadTrigger) { _, _ in
            loadLessonsAndStudentsIfNeeded()
        }
        // Debounce: saves arrive in bursts (bulk edits, CloudKit merge batches).
        // Coalesce them so the change-token fetches run once the dust settles,
        // not once per save (same pattern as StudentsView). Saves that touch
        // nothing this screen reads (attendance, album notes, sync bookkeeping)
        // are dropped before the debounce, unless the day has turned since the
        // last build. Only while on screen: a hidden iPad tab catches up
        // once when it comes back.
        .onReceiveWhenVisible(
            NotificationCenter.default.publisher(for: .NSManagedObjectContextDidSave)
                // @Sendable: runs on the saving context's queue (see onPresentationDataChange).
                .map { @Sendable note in Self.saveTouchesAgenda(note.userInfo) }
                .receive(on: RunLoop.main)
                .filter { touches in
                    touches || !AppCalendar.shared.isDate(partitionBuiltAt, inSameDayAs: Date())
                }
                .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
        ) {
            refreshAfterSave()
        }
        // The pill's window is the next three school days from today.
        .onChange(of: workspaceKindRaw) { _, _ in
            rebuildBeforeLesson()
        }
        // Back from History, the grid's pill is there again.
        .onChange(of: workListRaw) { _, _ in
            rebuildBeforeLesson()
        }
        // A new day moves the pill's window and every work's age (the Work
        // column's quiet days and the printed sheet's "Nd").
        .onCalendarDayChange {
            rebuildPartition()
        }
        .onChange(of: searchText) { _, newValue in
            searchDebounceTask?.cancel()
            searchDebounceTask = Task {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                debouncedSearchText = newValue
            }
        }
        .onChange(of: appRouter.lessonsAndWorkRequest?.id) { _, _ in
            consumeWorkspaceRequestIfNeeded()
        }
        .onChange(of: windowSectionRequests?.lessonsAndWork?.id) { _, _ in
            consumeWorkspaceRequestIfNeeded()
        }
        .onDisappear {
            searchDebounceTask?.cancel()
        }
    }

    @ViewBuilder
    private var workspaceContent: some View {
        #if os(macOS)
        workspaceBody
        #else
        VStack(spacing: 0) {
            mobileHeader
            Divider()
            workspaceBody
        }
        #endif
    }

    /// The half's live list over the Scheduled calendar, or its History or
    /// the Work half's board or chart, which fill the workspace
    /// (`WorksAgendaView+History.swift`, `+Board.swift`, `+Chart.swift`).
    @ViewBuilder
    private var workspaceBody: some View {
        if showsHistory {
            workspaceHistory
        } else if showsBoard {
            workBoard
        } else if showsChart {
            workChart
        } else {
            workspaceSplit
        }
    }

    /// The half the guide is working in. Scheduled is neither of them — it is
    /// the pane underneath, because a schedule is a destination, not a peer
    /// list you switch to.
    @ViewBuilder
    var workspaceWorkbench: some View {
        switch workspaceKind {
        case .presentations:
            LessonsAndWorkPresentationsView(
                searchText: debouncedSearchText,
                focusedPresentationID: focusedPresentationID,
                selection: presentationSelection,
                studentIDsWithUpcomingLessons: studentIDsWithUpcomingLessons
            )

        case .work:
            // The Work page (2026-12-10, plan "Work page"): children down the
            // left, each child's open work with Done / Keep practicing / Set
            // aside. The old grid (`LessonsAndWorkWorkView`) stays in the
            // project until the trial decides.
            ChildrenWorkView(
                openWork: Array(openWork).uniqueByID,
                ownership: workOwnership,
                roster: rosterStudents,
                lessonsByID: lessonsByID,
                searchText: debouncedSearchText,
                onOpenWork: openDetail,
                focusedWorkID: focusedWorkID
            )

        case .reports:
            LessonsAndWorkReportsView(
                searchText: debouncedSearchText,
                studentsByID: studentsByID,
                onOpenWork: openDetail
            )
        }
    }

    var searchPrompt: String { workspaceList.searchPrompt(in: workspaceKind) }

    /// True when the work grid is on screen, and so its sort, kind chips and
    /// print/export controls apply. Not under History, which is a list, or
    /// the chart, which prints itself.
    var showsWorkGrid: Bool { workspaceKind == .work && workspaceList == .open }
}

// The `#Preview` closure is expanded and type-checked in every compiler job
// for the module; a private view is checked once, in this file's job.
private struct WorksAgendaViewPreview: View {
    var body: some View {
        let stack = CoreDataStack.preview
        let ctx = stack.viewContext

        let s = CDStudent(context: ctx)
        s.firstName = "Ada"; s.lastName = "Lovelace"; s.birthday = Date(); s.level = .upper
        let l = CDLesson(context: ctx)
        l.name = "Long Division"; l.area = "Math"; l.sequence = "Ops"
        let w = CDWorkModel(context: ctx)
        w.status = .active; w.studentID = s.id?.uuidString ?? ""; w.lessonID = l.id?.uuidString ?? ""

        return WorksAgendaView()
            .previewEnvironment(using: stack)
            .environment(SaveCoordinator.preview)
    }
}

#Preview {
    WorksAgendaViewPreview()
}
