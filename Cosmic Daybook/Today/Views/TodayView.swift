// TodayView.swift
// Today hub showing lessons, scheduled check-ins, follow-ups, and completions.
// Integrated AttendanceView expansion logic with fixed roll-down animation.
//
// Split into multiple files for maintainability:
// - TodayView.swift (this file) - Main view structure and body
// - Sections/TodayView*Section.swift - The list sections (lessons, calendar, etc.)
// - TodayViewHeader.swift - Header and attendance strip components
// - TodayViewHelpers.swift - School day helpers and utility functions
// - TodayViewListRows.swift - Individual row components
// - AttendanceExpandedView.swift - Expanded attendance grid
// - TodayView+Sheets.swift - ActiveSheet and the sheets modifier
// - TodayRootView.swift - Owns the view model; what the root detail shows

import SwiftUI
import CoreData
import UniformTypeIdentifiers
#if os(iOS)
import MessageUI
import UIKit
#endif
#if os(macOS)
import AppKit
#endif

// Today hub view. Binds to TodayViewModel and renders multiple sections.
struct TodayView: View {
    // MARK: - Environment
    @Environment(\.managedObjectContext) var viewContext
    @Environment(\.appRouter) var appRouter
    @Environment(\.dependencies) var dependencies
    @Environment(\.calendar) var calendar
    @Environment(\.scenePhase) private var scenePhase
    #if os(iOS)
    /// RootView's corner controls, on the iPads that draw them in the corner.
    @Environment(\.todayCornerControls) var cornerControls
    #elseif os(macOS)
    /// RootView's banners (Sample Class, school year, iCloud), drawn here at
    /// the top of the page on the Mac (`todayWarningBanners`).
    @Environment(\.todayWarningBanners) private var warningBanners
    #endif
    @Environment(RestoreCoordinator.self) var restoreCoordinator
    @Environment(SaveCoordinator.self) var saveCoordinator
    #if os(macOS)
    @Environment(\.openWindow) var openWindow
    #endif
    #if os(iOS)
    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    #endif

    // MARK: - ViewModel
    /// Made once by `TodayRootView`, which keeps it while the screen is up.
    let viewModel: TodayViewModel

    // MARK: - Navigation State
    @State var selectedWorkID: UUID?
    @State var selectedLessonAssignment: CDLessonAssignment?
    @State var activeSheet: ActiveSheet?
    /// Done for the Morning / Day's sheet (`TodayView+DoneFor`).
    @State var doneForProposal: TodayDoneFor.Proposal?
    /// Start or Finish on a lesson row (`LessonFlowHost`).
    @State var lessonFlow: LessonFlowRequest?
    /// A lesson row tapped: the lesson page, opening on its ready check.
    @State var openedLesson: TodayOpenedLesson?
    @State var noteBeingEdited: CDNote?
    /// Recent observations are private: folded on every visit, after a
    /// minute with no taps or scrolls, and when the app goes to the
    /// background (`TodayView+RecentNotesFold`). Never saved.
    @State var isRecentNotesOpen = false
    /// The last tap or scroll while they're open; the body never reads it,
    /// so marking it redraws nothing.
    @State var recentNotesLastActivity = Date.now

    // MARK: - Attendance State
    @State var isAttendanceExpanded = false
    @State var isAttendanceSheetPresented = false // the iPad's Attendance button
    @State var lateStudentNames: [String] = [] // the band's late children
    @State var isDatePickerPresented = false // the Go to Date popover
    @AppStorage(UserDefaultsKeys.quickCaptureButtonVisible) var isQuickCaptureButtonVisible = true

    // MARK: - Toast State
    @State var toastMessage: String?

    @Environment(\.judaicAddOn) var judaicAddOn

    // MARK: - Meeting State
    @State var selectedMeetingStudentID: UUID?
    @State var selectedMeetingID: UUID?

    // MARK: - Todo State
    @State var selectedTodoItem: CDTodoItem?
    /// A lesson's album page or its pages, beside the day (`TodayPanel`).
    @State var todayPanel: TodayPanel?
    /// The lesson whose pages fill the teaching view (`LessonTeachingView`).
    @State var teachingID: UUID?
    @State var teachingOrder: [UUID] = [] // for Next lesson (`LessonPagesNext.stops`)

    // MARK: - Done Today / Day Cards State
    @AppStorage(UserDefaultsKeys.todayDoneTodayExpanded) var isDoneTodayExpanded: Bool = false
    /// Which Also today lines are open (`TodayAlsoToday.openLines`).
    @AppStorage(UserDefaultsKeys.todayAlsoTodayOpen) var alsoTodayOpenStored = TodayAlsoToday.defaultStored

    // MARK: - Wrap-up (`TodayView+WrapUp.swift`)
    @State var wrapUpClock = Date() // moved at 3 PM and on return to the app
    @State var wrapUpChoiceToken = 0 // re-reads the day's Teaching / Wrap-up choice

    // MARK: - Day Rollover
    /// The school-day-coerced date that currently represents "today".
    /// When the calendar day changes we only auto-advance `viewModel.date`
    /// if it still equals this anchor — a deliberately chosen date is kept.
    @State var todayAnchor: Date?
    /// The calendar day (`handleDayChange`), for the to-dos (`todoDay`).
    @State var realDay = AppCalendar.startOfDay(Date())

    /// The days the to-do section reads: on a weekend or a day off, the real
    /// day as well as the shown one (`TodayTodoDay`, bug hunt 2026-11-03 #53).
    var todoDay: TodayTodoDay {
        TodayTodoDay(
            shownDay: viewModel.date,
            realDay: realDay,
            schoolDayForRealDay: todayAnchor ?? nearestSchoolDaySync(to: realDay)
        )
    }

    // MARK: - Computed Properties

    /// Returns true if we're on iPhone compact layout where attendance has its own tab
    var isIPhoneCompact: Bool {
        #if os(iOS)
        return horizontalSizeClass == .compact
        #else
        return false
        #endif
    }

    // MARK: - Init
    init(viewModel: TodayViewModel) {
        self.viewModel = viewModel
    }

    // MARK: - Body

    var body: some View {
        foldsRecentNotesWhenIdle(teachingPresentation(on: rootContent))
            .task(priority: .userInitiated) {
                await handleViewAppear()
            }
            .task(id: viewModel.date) { await followWrapUpClock() }
            .onChange(of: calendar) { _, newCal in
                viewModel.setCalendar(newCal)
            }
            .onChange(of: viewModel.date) { _, newValue in
                handleDateChange(newValue)
            }
            .onChange(of: appRouter.planningInboxRefreshTrigger) { _, _ in
                viewModel.reload()
            }
            .onChange(of: appRouter.screenLanding, initial: true) { _, _ in takeThisWeekLanding() }
            .onChange(of: scenePhase) { _, newPhase in
                handleScenePhaseChange(newPhase)
            }
            #if os(macOS)
            .onChange(of: selectedWorkID) { _, workID in
                guard let workID else { return }
                openWindow(id: "WorkDetailWindow", value: workID)
                selectedWorkID = nil
            }
            .onChange(of: selectedLessonAssignment?.id) { _, _ in
                guard let lessonAssignmentID = selectedLessonAssignment?.id else { return }
                openWindow(id: "PresentationDetailWindow", value: lessonAssignmentID)
                selectedLessonAssignment = nil
            }
            .onChange(of: noteBeingEdited?.id) { _, _ in
                guard let noteID = noteBeingEdited?.id else { return }
                openWindow(id: "NoteEditorWindow", value: noteID)
                noteBeingEdited = nil
            }
            .onChange(of: selectedMeetingStudentID) { _, studentID in
                guard let studentID else { return }
                openWindow(
                    id: "MeetingSessionWindow",
                    value: MeetingSessionWindowPayload(
                        studentID: studentID,
                        scheduledMeetingID: selectedMeetingID
                    )
                )
                selectedMeetingStudentID = nil
                selectedMeetingID = nil
            }
            #endif
            // Only while on screen: a TabView keeps Today alive behind the
            // other tabs. The `.task` reload on appear waits out a 400 ms
            // debounce, so a save missed while hidden is caught up once, at
            // once, on return, and the notes are as fresh as they were.
            .onReceiveWhenVisible(NotificationCenter.default.publisher(for: .noteDidSave)) {
                viewModel.reload()
            }
            .onCalendarDayChange {
                handleDayChange()
            }
            .modifier(TodayViewSheets(
                selectedWorkID: $selectedWorkID,
                selectedLessonAssignment: $selectedLessonAssignment,
                activeSheet: $activeSheet,
                selectedTodoItem: $selectedTodoItem,
                noteBeingEdited: $noteBeingEdited,
                selectedMeetingStudentID: $selectedMeetingStudentID,
                selectedMeetingID: $selectedMeetingID,
                viewContext: viewContext,
                upNext: viewModel.upNext,
                onReload: { viewModel.reload() },
                onToast: { toast($0) },
                name: { displayNameForID($0) },
                onSweepGiven: { openSweepGiven($0) },
                onWrapUp: { openWrapUp() },
                onDoneFor: { askDoneFor($0) }
            ))
            .sheet(item: $doneForProposal) { proposal in
                TodayDoneForSheet(proposal: proposal) { moveDoneFor(proposal, thenWrapUp: $0) }
            }
            .lessonFlow($lessonFlow, model: viewModel.upNext, makeGiven: { givenModel(for: $0) }) { line in
                viewModel.reload()
                if let line { toast(line) }
            }
            .sheet(item: $openedLesson) { opened in
                UpNextLessonSheet(
                    opened: opened.lesson, model: viewModel.upNext, names: opened.names,
                    onChange: { viewModel.reload() }, onClose: { openedLesson = nil }
                )
            }
            .overlay(alignment: .top) {
                // A binding, not the value: only the overlay's own body reads
                // the message, so a toast coming and going redraws it alone.
                TodayToastOverlay(message: $toastMessage)
            }
            #if os(iOS)
            .sheet(isPresented: $isAttendanceSheetPresented) { attendanceSheet }
            #endif
    }

    @ViewBuilder
    private var rootContent: some View {
        if restoreCoordinator.isRestoring {
            restoringView
        } else {
            mainContent
        }
    }

    // MARK: - View Components

    private var restoringView: some View {
        VStack(spacing: 16) {
            ProgressView().controlSize(.large)
            Text("Restoring your backup…")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var mainContent: some View {
        NavigationStack {
            bandAndList
            // "Today" only on today itself; another day shows its short date
            // (`TodayDayHeading`). The Mac's full date is the headline above
            // the band, so its window keeps no subtitle.
            .navigationTitle(dayHeading.navigationTitle)
            #if os(macOS)
            .toolbar { macOSTodayToolbarContent }
            #else
            .navigationSubtitle(dayHeading.phoneSubtitle)
            .toolbar { toolbarContent }
            #endif
        }
    }

    @ViewBuilder
    private var bandAndList: some View {
        let stack = VStack(spacing: 0) {
            // The Mac draws the band (and its grid, when open) above the
            // columns. The iPhone has an Attendance tab, and the iPad a toolbar
            // button (plan "Today in two halves", `attendanceToolbarItem`).
            #if os(macOS)
            dateHeadline
            warningBanners
            attendanceSection
            #endif
            listContent
                .safeAreaPadding(.bottom, quickCaptureClearance)
        }
        #if os(macOS)
        todoInspector(on: stack)
        #else
        todayPanelInspector(on: stack) // on band and list together (see `albumPagePanel`)
        #endif
    }

    private var attendanceSection: some View {
        VStack(spacing: 0) {
            attendanceStrip
                .padding(.horizontal, 16)

            // Unrolls down from the band and rolls back up into it: the panel
            // moves within a clipped box that starts at the band's lower edge,
            // so it never slides over the band from the top of the window.
            VStack(spacing: 0) {
                if isAttendanceExpanded {
                    AttendanceExpandedView(
                        date: viewModel.date,
                        isNonSchoolDay: isNonSchoolDaySync(viewModel.date),
                        onChange: { viewModel.reload() },
                        onToast: { message in toast(message) },
                        fitsContent: true
                    )
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .transition(.move(edge: .top))
                }
            }
            .clipped()
        }
        .padding(.top, 10)
        .padding(.bottom, isAttendanceExpanded ? 8 : 10)
        // The whole class shows before the lessons below take what's left.
        .layoutPriority(1)
    }

    // `listContent` and the macOS two-column layout live in
    // TodayViewSectionOrder.swift, beside the ordering they express.

    // MARK: - Event Handlers

    // PERF: Structured concurrency — the calendar sync inherits .task
    // cancellation (no more fire-and-forget Task blocks).
    // The ready queue is not invalidated here: its change flag already covers
    // every input, so a return with nothing changed keeps the queue it has.
    private func handleViewAppear() async {
        viewModel.lessonCatalog = dependencies.lessonCatalog
        viewModel.setCalendar(calendar)
        async let calendarSync: Void = syncCalendarEvents()
        let coerced = nearestSchoolDaySync(to: viewModel.date)
        if coerced != viewModel.date {
            viewModel.date = AppCalendar.startOfDay(coerced)
        }
        if todayAnchor == nil {
            todayAnchor = AppCalendar.startOfDay(coerced)
        }
        handleDayChange()
        // The first read at once, not after the 400 ms debounce the lines
        // above asked for (it clears that request, so the debounce reads
        // nothing more): a new window showed "Nothing scheduled" meanwhile.
        if !viewModel.hasLoaded { viewModel.reload() }
        // Await the sync — cancellation propagates automatically when view disappears
        await calendarSync
    }

    private func handleScenePhaseChange(_ newPhase: ScenePhase) {
        switch newPhase {
        case .active:
            wrapUpClock = Date()
            // Resume syncs when app becomes active
            Task {
                await syncCalendarEvents()
            }
        case .background:
            isRecentNotesOpen = false
        case .inactive:
            // App is inactive or in background - expensive syncs will be paused automatically
            // because sync Tasks check for cancellation
            break
        @unknown default:
            break
        }
    }

    /// Rolls `viewModel.date` forward when the calendar day changes so agenda
    /// and attendance actions (e.g. "Mark N Present") never target a stale
    /// "today" after an overnight suspension. Idempotent — called at midnight,
    /// on scene activation, and on appear.
    private func handleDayChange() {
        realDay = AppCalendar.startOfDay(Date())
        let newAnchor = AppCalendar.startOfDay(nearestSchoolDaySync(to: Date()))
        guard newAnchor != todayAnchor else { return }
        if todayAnchor == nil || viewModel.date == todayAnchor {
            viewModel.date = newAnchor
        }
        todayAnchor = newAnchor
    }

    private func handleDateChange(_ newValue: Date) {
        let coerced = nearestSchoolDaySync(to: newValue)
        let startOfDay = AppCalendar.startOfDay(coerced)

        // Only update if the coerced date is different to prevent feedback loops
        if startOfDay != newValue && startOfDay != AppCalendar.startOfDay(newValue) {
            viewModel.date = startOfDay
        }
    }

    private func syncCalendarEvents() async {
        await eventKitSync.syncCalendarEvents()
    }

    /// Today's Calendar work, through this classroom's service.
    var eventKitSync: TodayEventKitSync {
        TodayEventKitSync(dependencies: dependencies)
    }
}
