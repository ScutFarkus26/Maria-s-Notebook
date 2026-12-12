import Combine
import CoreData
import OSLog
import SwiftUI
import UniformTypeIdentifiers

// Top-level view for managing and browsing students.
//
// - iPhone and iPad: a NavigationSplitView. The sidebar is the roster (search,
//   the level filter with counts, compact rows grouped by level, and at the
//   foot the warning legend and the one way to former students); the detail
//   is the selected child's record.
// - Mac: a resizable two-pane workspace — the roster table (child, today, last
//   lesson, up next, observed, work) under the level filter, and beside it the
//   open record.
//
// Every row shows the same signals in every sort (`RosterSignals`), with one
// overdue rule; the sort only orders.
struct StudentsView: View {
    @Environment(\.managedObjectContext) var viewContext
    @Environment(\.appRouter) private var appRouter
    /// This window's New Student (File menu, sidebar).
    @Environment(\.windowCreateRequests) private var windowCreateRequests
    @Environment(\.calendar) var calendar
    @Environment(\.dependencies) var dependencies
    #if os(iOS)
    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    #endif

    /// Every student once, from the workspace's live roster (`RosterStore`
    /// already drops CloudKit duplicate-ID artifacts).
    var uniqueStudents: [CDStudent] { dependencies.roster.all }
    var uniqueStudentIDs: [UUID] { uniqueStudents.compactMap(\.id) }

    @State var viewModel = StudentsViewModel()

    // MARK: - Persisted Display Options
    @AppStorage(UserDefaultsKeys.studentsViewSortOrder) var studentsSortOrderRaw: String = "alphabetical"
    @AppStorage(UserDefaultsKeys.studentsViewSelectedFilter) var studentsFilterRaw: String = "all"

    // MARK: - State
    @State var searchText: String = ""
    @State var showingAddStudent = false
    @State var showingRollover = false
    @State var selectedStudentID: UUID?
    /// Former students in place of the class (Mac), or opened at the foot of the list.
    @State var isShowingFormerStudents = false
    @State var rosterSheet: RosterSheet?
    /// The sheet `rosterSheet` held, for its `onDismiss` (which runs after it is cleared).
    @State private var lastRosterSheet: RosterSheet?
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    /// A quick action started from a roster row.
    enum RosterSheet: Identifiable {
        case observe(UUID)
        case lessonDraft(UUID)

        var id: String {
            switch self {
            case .observe(let id): return "observe-\(id)"
            case .lessonDraft(let id): return "lesson-\(id)"
            }
        }
    }

    // MARK: - Body

    var body: some View {
        // Derived once per render; every pane reads this one snapshot.
        let snapshot = makeSnapshot()
        Group {
            #if os(macOS)
            if isWholeClassOpen {
                WholeClassView(onBack: { selectedStudentID = nil })
            } else {
                macWorkspace(snapshot)
            }
            #else
            NavigationSplitView(columnVisibility: $columnVisibility) {
                sidebarColumn(snapshot)
            } detail: {
                detailColumn
            }
            .navigationSplitViewStyle(.balanced)
            #endif
        }
        .sheet(isPresented: $showingAddStudent) {
            AddStudentView()
                .presentationSizingFitted()
        }
        .sheet(isPresented: $showingRollover) {
            SchoolYearRolloverView()
                #if os(macOS)
                .frame(minWidth: 640, minHeight: 560)
                #endif
        }
        .sheet(item: $rosterSheet, onDismiss: discardEmptyLessonDraft) { sheet in
            switch sheet {
            case .observe(let studentID):
                QuickNoteSheet(initialStudentID: studentID)
            case .lessonDraft(let draftID):
                PresentationDraftSheet(id: draftID) { rosterSheet = nil }
                    .largeSheetSizing()
            }
        }
        .onChange(of: appRouter.navigationDestination) { _, destination in
            handleNavigationDestinationChange(destination)
        }
        .onChange(of: windowCreateRequests?.pending) { handleWindowCreateRequest() }
        // Whole class asked for from elsewhere: the Go menu, an old Notes or
        // Class Grid row, Show in Checklist.
        .onChange(of: appRouter.screenLanding, initial: true) { _, _ in takeWholeClassLanding() }
        #if os(iOS)
        .onChange(of: selectedStudentID) { _, _ in wholeClassSelectionChanged() }
        #endif
        .onAppear {
            repairManualOrder()
            refreshSignals()
            // A request made before this tab first appeared (a Handoff from
            // another device switches to it and asks in one step).
            handleNavigationDestinationChange(appRouter.navigationDestination)
            handleWindowCreateRequest()
        }
        // Saves arrive in bursts (bulk edits, CloudKit merge batches), so the
        // view model waits 300 ms after the last one. Saves touching nothing
        // a signal is read from (work, todos, sync bookkeeping) are dropped
        // first. The view model then reloads only what moved: an attendance
        // tap reloads attendance alone.
        // Only while on screen: a TabView keeps this tab alive behind the
        // others, and `onAppear` catches up on return.
        .onReceiveWhenVisible(Self.signalChanges(), catchUpOnAppear: false) {
            requestSignalsRefresh()
        }
        // Left open overnight (a Mac), today's marks, birthdays and counts
        // move to the new day; the view model's day stamp makes this a rebuild.
        .onCalendarDayChange { refreshSignals() }
        .onChange(of: uniqueStudentIDs) { _, _ in repairManualOrder() }
    }

    // MARK: - Detail Column (iPhone, iPad)

    var selectedStudent: CDStudent? {
        guard let id = selectedStudentID else { return nil }
        return dependencies.roster.student(id: id)
    }

    /// True while the Whole class page is open in place of a child.
    var isWholeClassOpen: Bool { selectedStudentID == WholeClassView.selectionID }

    @ViewBuilder
    private var detailColumn: some View {
        if isWholeClassOpen {
            #if os(iOS)
            // The iPad gives the page the whole width, with its own way back.
            let back: (() -> Void)? = horizontalSizeClass == .regular ? { selectedStudentID = nil } : nil
            WholeClassView(onBack: back)
            #else
            WholeClassView()
            #endif
        } else if let student = selectedStudent {
            studentRecord(student)
                .navigationTitle(student.fullName)
                .inlineNavigationTitle()
        } else {
            noChildOpen
        }
    }

    /// The detail pane with no child open (iPad, Mac).
    var noChildOpen: some View {
        ContentUnavailableView {
            Label("No Child Open", systemImage: "person.crop.circle")
        } description: {
            #if os(macOS)
            Text("Click a child to open their page.")
            #else
            Text("Tap a child to open their page.")
            #endif
        }
    }

    func studentRecord(_ student: CDStudent) -> some View {
        StudentDetailView(student: student, isInline: true, onDone: { selectedStudentID = nil })
            // The object, not the UUID: when a student leaves the classroom share her
            // row is replaced by a copy with the same id (`ClassroomShareRelease`), and a
            // view kept for the old object would read a deleted row.
            .id(student.objectID)
    }

    // MARK: - Signals

    /// Saves and imports that can move a roster signal, delivered on the main
    /// run loop. Not debounced here: the view re-creates this publisher on
    /// every update, which would drop a pending debounced value, so the
    /// debounce lives in `StudentsViewModel.requestRefresh`, on the model
    /// that outlives updates.
    private static func signalChanges() -> some Publisher<Void, Never> {
        let center = NotificationCenter.default
        let saves = center.publisher(for: .NSManagedObjectContextDidSave)
            // @Sendable: runs on the saving context's queue (see onPresentationDataChange).
            .filter { @Sendable note in saveTouchesSignals(note.userInfo) }
            .map { @Sendable _ in () }
        let imports = center.publisher(for: .presentationDataDidChange)
            .filter { @Sendable note in
                let key = PersistentHistoryProcessor.changedEntityNamesKey
                guard let changed = note.userInfo?[key] as? Set<String> else { return true }
                return !changed.isDisjoint(with: StudentsViewModel.signalInputEntities)
            }
            .map { @Sendable _ in () }
        return saves.merge(with: imports)
            .receive(on: RunLoop.main)
    }

    func refreshSignals() {
        viewModel.readsUpNext = !dependencies.isSampleClassroom
        viewModel.refreshIfNeeded(viewContext: viewContext, calendar: calendar, students: uniqueStudents)
    }

    /// `refreshSignals()` once a burst of saves has settled, with the roster
    /// as it is by then.
    private func requestSignalsRefresh() {
        viewModel.readsUpNext = !dependencies.isSampleClassroom
        let roster = dependencies.roster
        viewModel.requestRefresh(viewContext: viewContext, calendar: calendar) { roster.all }
    }

    // MARK: - Row Actions

    func addObservation(for student: CDStudent) {
        guard let id = student.id else { return }
        rosterSheet = .observe(id)
    }

    /// Opens a new presentation with this child already on it, the lesson
    /// picker focused — the same draft the toolbar's New Presentation makes.
    func giveLesson(to student: CDStudent) {
        guard let studentID = student.id else { return }
        let draft = PresentationFactory.makeDraft(lessonID: UUID(), studentIDs: [studentID], context: viewContext)
        dependencies.saveCoordinator.save(viewContext, reason: "Create presentation draft")
        if let draftID = draft.id {
            rosterSheet = .lessonDraft(draftID)
            lastRosterSheet = rosterSheet
        }
    }

    /// The draft closed before a lesson was picked is removed. The draft
    /// sheet only removes one with no children, and this one starts with a child.
    private func discardEmptyLessonDraft() {
        guard case .lessonDraft(let draftID)? = lastRosterSheet else { return }
        lastRosterSheet = nil
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(format: "id == %@", draftID as CVarArg)
        guard let draft = viewContext.safeFetch(request).first,
              draft.state == .draft, draft.lesson == nil else { return }
        viewContext.delete(draft)
        dependencies.saveCoordinator.save(viewContext, reason: "Discard empty presentation draft")
    }

    // MARK: - Manual Order

    /// The view model numbers and separates the places; the view only asks.
    private func repairManualOrder() {
        viewModel.repairManualOrderIfNeeded(uniqueStudents, saver: rosterSaver)
    }

    /// Moves a child within `subset`, the rows of one level section.
    func handleManualReorder(from source: IndexSet, to destination: Int, in subset: [CDStudent]) {
        guard sortOrder == .manual else { return }
        viewModel.moveInManualOrder(
            from: source, to: destination, in: subset, allStudents: uniqueStudents, saver: rosterSaver
        )
    }

    private var rosterSaver: RosterSaver {
        RosterSaver(context: viewContext, coordinator: dependencies.saveCoordinator)
    }
}

// MARK: - Navigation Helpers

extension StudentsView {
    /// Opens the sheet this window asked for, which also brought it here.
    private func handleWindowCreateRequest() {
        switch windowCreateRequests?.consumeStudentRequest() {
        case .newStudent: showingAddStudent = true
        case .newLesson, .endOfDaySweep, nil: break
        }
    }

    /// Opens the Whole class page on the tab a landing names.
    private func takeWholeClassLanding() {
        guard let tab = appRouter.consumeScreenLanding(where: { landing -> WholeClassTab?? in
            if case .wholeClass(let tab) = landing { return .some(tab) }
            return nil
        }) else { return }
        if let tab {
            UserDefaults.standard.set(tab.rawValue, forKey: UserDefaultsKeys.wholeClassTab)
        }
        selectedStudentID = WholeClassView.selectionID
    }

    #if os(iOS)
    /// The iPad's Whole class takes the whole width while it is open.
    func wholeClassSelectionChanged() {
        guard horizontalSizeClass == .regular else { return }
        columnVisibility = isWholeClassOpen ? .detailOnly : .all
    }
    #endif

    private func handleNavigationDestinationChange(_ destination: AppRouter.NavigationDestination?) {
        guard let destination else { return }
        if case .newStudent = destination {
            showingAddStudent = true
            appRouter.clearNavigation()
        } else if case .openStudentDetail(let studentID) = destination {
            selectedStudentID = studentID
            appRouter.clearNavigation()
        }
    }
}
