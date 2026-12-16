import Combine
import CoreData
import OSLog
import SwiftUI
import UniformTypeIdentifiers

// Top-level view for managing and browsing students (students pills, 2026-12-12).
//
// One page on every platform: the slim Whole class row, then the children as
// pills in a section per level, and a footer with the overdue key and the way
// to former students (`StudentsView+Pills`).
//
// - Mac and a full-size iPad: picking a child narrows the pills to a column
//   about 400 pt wide and slides her page in beside it. Her pill again, the
//   page's ✕ or Esc closes it.
// - iPhone and iPad mini (compact width): the same pills, a little larger;
//   a tap pushes her page, and Back returns.
//
// Every pill reads the same signals (`RosterSignals`), with one overdue rule.
struct StudentsView: View {
    @Environment(\.managedObjectContext) var viewContext
    @Environment(\.appRouter) private var appRouter
    /// This window's New Student (File menu, sidebar).
    @Environment(\.windowCreateRequests) private var windowCreateRequests
    @Environment(\.calendar) var calendar
    @Environment(\.dependencies) var dependencies
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Hebrew birthdays on the pills, with the Jewish school add-on's switch.
    @Environment(\.judaicAddOn) var addOn
    #if !os(macOS)
    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    #endif

    /// Every student once, from the workspace's live roster (`RosterStore`
    /// already drops CloudKit duplicate-ID artifacts).
    var uniqueStudents: [CDStudent] { dependencies.roster.all }

    @State var viewModel = StudentsViewModel()

    // MARK: - State
    @State var searchText: String = ""
    @State var showingAddStudent = false
    @State var showingRollover = false
    @State var selectedStudentID: UUID?
    /// Former students in place of the class.
    @State var isShowingFormerStudents = false
    @State var rosterSheet: RosterSheet?
    /// The pills take the arrow keys while a child is open beside them.
    @FocusState var pillsFocused: Bool
    /// "Find a child" has the keyboard: Esc is the field's, not her page's.
    @FocusState var searchFocused: Bool

    /// A quick action started from a pill's menu.
    enum RosterSheet: Identifiable {
        case observe(UUID)
        case giveLesson(CDStudent)

        var id: String {
            switch self {
            case .observe(let id): return "observe-\(id)"
            case .giveLesson(let student): return "lesson-\(student.objectID)"
            }
        }
    }

    // MARK: - Body

    var body: some View {
        // Derived once per render; every pane reads this one snapshot.
        let snapshot = makeSnapshot()
        content(snapshot)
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
            .sheet(item: $rosterSheet) { sheet in
                switch sheet {
                case .observe(let studentID):
                    QuickNoteSheet(initialStudentID: studentID)
                case .giveLesson(let student):
                    GiveLessonSheet(student: student) { rosterSheet = nil }
                }
            }
            .onChange(of: appRouter.navigationDestination) { _, destination in
                handleNavigationDestinationChange(destination)
            }
            .onChange(of: windowCreateRequests?.pending) { handleWindowCreateRequest() }
            // Whole class asked for from elsewhere: the Go menu, an old Notes or
            // Class Grid row, Show in Checklist.
            .onChange(of: appRouter.screenLanding, initial: true) { _, _ in takeWholeClassLanding() }
            .onAppear {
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
    }

    @ViewBuilder
    private func content(_ snapshot: RosterSnapshot) -> some View {
        #if os(macOS)
        // The app's own split view supplies the navigation; a second container
        // here would inset the page by the sidebar again.
        if isWholeClassOpen {
            WholeClassView(onBack: closeChild)
        } else {
            workspace(snapshot)
        }
        #else
        NavigationStack {
            if usesCompactPage {
                compactPage(snapshot)
            } else if isWholeClassOpen {
                WholeClassView(onBack: closeChild)
            } else {
                workspace(snapshot)
            }
        }
        #endif
    }

    // MARK: - Mac and full-size iPad

    /// The pills, and the open child's page sliding in beside them.
    private func workspace(_ snapshot: RosterSnapshot) -> some View {
        let open = selectedStudent
        return HStack(spacing: 0) {
            // Real minimum widths, as the old split view had: measured at no
            // width, the pills' footer reports a height taller than the
            // screen, and that becomes the window's minimum height.
            pillsPage(snapshot, isLarge: false, isNarrow: open != nil)
                .frame(
                    minWidth: Self.pillColumnMinWidth,
                    maxWidth: open == nil ? .infinity : Self.pillColumnWidth,
                    maxHeight: .infinity
                )
            if let student = open {
                Divider()
                // Her page keeps one container while a different child is
                // picked, so only opening and closing slide.
                ZStack {
                    StudentDetailView(
                        student: student, isInline: true, onDone: closeChild, onClose: closeChild
                    )
                    // The object, not the UUID: when a student leaves the classroom share her
                    // row is replaced by a copy with the same id (`ClassroomShareRelease`), and a
                    // view kept for the old object would read a deleted row.
                    .id(student.objectID)
                }
                .frame(minWidth: Self.childPageMinWidth, maxWidth: .infinity, maxHeight: .infinity)
                .transition(.move(edge: .trailing))
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0), value: open != nil)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            // Esc closes her page, except while typing in Find a child, where
            // it belongs to the field.
            if open != nil, !searchFocused {
                Button("", action: closeChild)
                    .keyboardShortcut(.cancelAction)
                    .hidden()
            }
        }
        .pageChrome(self, snapshot)
    }

    static let pillColumnWidth: CGFloat = 400
    static let pillColumnMinWidth: CGFloat = 300
    static let childPageMinWidth: CGFloat = 340

    // MARK: - iPhone and iPad mini

    #if !os(macOS)
    /// iPhone, a narrow window, and the iPad mini, whose tabs hand each page
    /// the iPad's regular size class (`RootAdaptiveTabs.usesBottomTabBar`).
    private var usesCompactPage: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact || RootAdaptiveTabs.usesBottomTabBar
        #else
        horizontalSizeClass == .compact
        #endif
    }
    #endif

    /// The pills, a little larger; a tap pushes her page.
    private func compactPage(_ snapshot: RosterSnapshot) -> some View {
        pillsPage(snapshot, isLarge: true, isNarrow: false)
            .pageChrome(self, snapshot)
            .navigationDestination(item: $selectedStudentID) { id in
                pushedPage(id)
            }
    }

    @ViewBuilder
    private func pushedPage(_ id: UUID) -> some View {
        if id == WholeClassView.selectionID {
            WholeClassView()
        } else if let student = dependencies.roster.student(id: id) {
            StudentDetailView(student: student, isInline: true, onDone: closeChild)
                .id(student.objectID)
                .navigationTitle(student.fullName)
                .inlineNavigationTitle()
        } else {
            ContentUnavailableView("Student Not Found", systemImage: "person.slash")
        }
    }

    // MARK: - Selection

    var selectedStudent: CDStudent? {
        guard let id = selectedStudentID, id != WholeClassView.selectionID else { return nil }
        return dependencies.roster.student(id: id)
    }

    /// True while the Whole class page is open in place of the pills.
    var isWholeClassOpen: Bool { selectedStudentID == WholeClassView.selectionID }

    func closeChild() {
        selectedStudentID = nil
    }

    /// Her pill: opens her page, or closes it when it is already open.
    func pick(_ student: CDStudent) {
        guard let id = student.id else { return }
        selectedStudentID = selectedStudentID == id ? nil : id
        pillsFocused = true
    }

    /// ←/↑ and →/↓ step through the pills in the order they are shown.
    func step(_ offset: Int, in ids: [UUID]) -> KeyPress.Result {
        guard !ids.isEmpty else { return .ignored }
        guard let current = selectedStudentID, let index = ids.firstIndex(of: current) else {
            selectedStudentID = offset > 0 ? ids.first : ids.last
            return .handled
        }
        selectedStudentID = ids[min(max(index + offset, 0), ids.count - 1)]
        return .handled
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
        viewModel.refreshIfNeeded(viewContext: viewContext, calendar: calendar, students: uniqueStudents)
    }

    /// `refreshSignals()` once a burst of saves has settled, with the roster
    /// as it is by then.
    private func requestSignalsRefresh() {
        let roster = dependencies.roster
        viewModel.requestRefresh(viewContext: viewContext, calendar: calendar) { roster.all }
    }

    // MARK: - Pill Actions

    func addObservation(for student: CDStudent) {
        guard let id = student.id else { return }
        rosterSheet = .observe(id)
    }

    /// Give a lesson: her next lessons first, or a search (`GiveLessonSheet`).
    func giveLesson(to student: CDStudent) {
        rosterSheet = .giveLesson(student)
    }

    var addStudentMenu: some View {
        AddStudentMenu(
            onAddStudent: { showingAddStudent = true },
            onRollover: { showingRollover = true }
        )
    }
}

// MARK: - Title, search and toolbar

private extension View {
    /// The page's title, count, search field and add menu, on both layouts.
    func pageChrome(_ page: StudentsView, _ snapshot: RosterSnapshot) -> some View {
        self
            .navigationTitle(page.isShowingFormerStudents ? "Former Students" : "Students")
            .navigationSubtitle(
                page.isShowingFormerStudents
                    ? "\(snapshot.former.count) former"
                    : "\(snapshot.counts.inClass) in class"
            )
            #if os(macOS)
            .searchable(text: page.$searchText, placement: .toolbar, prompt: "Find a child")
            #else
            .searchable(text: page.$searchText, prompt: "Find a child")
            #endif
            .searchFocused(page.$searchFocused)
            .onSubmit(of: .search) {
                // The first pill on screen: the class is drawn by level.
                let pills = page.isShowingFormerStudents
                    ? snapshot.former : StudentsView.pillOrder(of: snapshot.shown)
                if let first = pills.first { page.selectedStudentID = first.id }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) { page.addStudentMenu }
            }
    }
}

// MARK: - Navigation Helpers

extension StudentsView {
    /// Opens the sheet this window asked for, which also brought it here.
    private func handleWindowCreateRequest() {
        switch windowCreateRequests?.consumeStudentRequest() {
        case .newStudent: showingAddStudent = true
        case .newLesson, .endOfDaySweep, .wrapUp, .doneFor, nil: break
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
