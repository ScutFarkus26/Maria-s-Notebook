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
import TipKit
#if os(iOS)
import MessageUI
import UIKit
#endif
#if os(macOS)
import AppKit
#endif

// Today hub view. Binds to TodayViewModel and renders multiple sections.
// swiftlint:disable:next type_body_length
struct TodayView: View {
    // MARK: - Environment
    @Environment(\.managedObjectContext) var viewContext
    @Environment(\.appRouter) var appRouter
    @Environment(\.dependencies) var dependencies
    @Environment(\.calendar) var calendar
    @Environment(\.scenePhase) private var scenePhase
    #if os(iOS)
    /// RootView's corner controls, on the iPads that draw them in the corner.
    @Environment(\.todayCornerControls) private var cornerControls
    #endif
    @Environment(RestoreCoordinator.self) var restoreCoordinator
    @Environment(SaveCoordinator.self) var saveCoordinator
    #if os(macOS)
    @Environment(\.openWindow) var openWindow
    #endif
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    // MARK: - ViewModel
    /// Made once by `TodayRootView`, which keeps it while the screen is up.
    let viewModel: TodayViewModel

    // MARK: - Navigation State
    @State var selectedWorkID: UUID?
    @State var selectedLessonAssignment: CDLessonAssignment?
    @State var activeSheet: ActiveSheet?
    @State var noteBeingEdited: CDNote?

    // MARK: - Attendance State
    @State var isAttendanceExpanded = false
    @State var lateStudentNames: [String] = [] // the band's late children
    @State var isDatePickerPresented = false // the Go to Date popover
    @AppStorage(UserDefaultsKeys.quickCaptureButtonVisible) var isQuickCaptureButtonVisible = true

    // MARK: - Toast State
    @State var toastMessage: String?

    #if os(iOS)
    let pullToRefreshTip = PullToRefreshTip()
    @Environment(\.isSampleClassroom) var isSampleClassroom
    @Environment(\.judaicAddOn) var judaicAddOn
    #endif

    // MARK: - Meeting State
    @State var selectedMeetingStudentID: UUID?
    @State var selectedMeetingID: UUID?

    // MARK: - Todo State
    @State var selectedTodoItem: CDTodoItem?
    @State var albumPanelPage: AlbumPanelPage? // a lesson's Album page, beside the day

    // MARK: - Done Today / Day Cards State
    @AppStorage(UserDefaultsKeys.todayDoneTodayExpanded) var isDoneTodayExpanded: Bool = false
    /// Bumped when a day card is dismissed to force the section to recompute.
    @State var dayCardsRefreshTrigger: Int = 0

    // MARK: - Day Rollover
    /// The school-day-coerced date that currently represents "today".
    /// When the calendar day changes we only auto-advance `viewModel.date`
    /// if it still equals this anchor — a deliberately chosen date is kept.
    @State private var todayAnchor: Date?
    /// The calendar day (`handleDayChange`), for the to-dos (`todoDay`).
    @State private var realDay = AppCalendar.startOfDay(Date())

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
        rootContent
            .task(priority: .userInitiated) {
                await handleViewAppear()
            }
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
                onSweepGiven: { openSweepGiven($0) }
            ))
            .overlay(alignment: .top) {
                // A binding, not the value: only the overlay's own body reads
                // the message, so a toast coming and going redraws it alone.
                TodayToastOverlay(message: $toastMessage)
            }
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
            .navigationTitle("Today")
            .navigationSubtitle(TodayHeaderText.subtitle(for: viewModel.date))
            #if os(macOS)
            .toolbar { macOSTodayToolbarContent }
            #else
            .toolbar { toolbarContent }
            #endif
        }
    }

    @ViewBuilder
    private var bandAndList: some View {
        let stack = VStack(spacing: 0) {
            // On iPhone compact, attendance has its own tab, so hide it here.
            // Otherwise render the strip (and expanded grid, if open) above the
            // list so the user can mark attendance without losing scroll position.
            if !isIPhoneCompact {
                attendanceSection
            }
            listContent
                .safeAreaPadding(.bottom, quickCaptureClearance)
        }
        #if os(macOS)
        todoInspector(on: stack)
        #else
        stack.albumPagePanel($albumPanelPage) // on band and list together (see `albumPagePanel`)
        #endif
    }

    private var attendanceSection: some View {
        VStack(spacing: 0) {
            attendanceStrip
                .padding(.horizontal, 16)

            if isAttendanceExpanded {
                AttendanceExpandedView(
                    date: viewModel.date,
                    isNonSchoolDay: isNonSchoolDaySync(viewModel.date),
                    onChange: { viewModel.reload() },
                    onToast: { message in toast(message) }
                )
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(.top, 10)
        .padding(.bottom, isAttendanceExpanded ? 8 : 10)
    }

    // `listContent` and the macOS two-column layout live in
    // TodayViewSectionOrder.swift, beside the ordering they express.

    #if os(iOS)
    /// ‹ Today ›, Go to Date, then +, as on the Mac; the day itself reads in
    /// the subtitle. The old date field (with ‹ › and a separate Today) ran
    /// the iPhone's bar out of room and folded Today and + into •••.
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        // The class control, search and sync dot, on the iPads that draw them
        // in the corner (`todayCornerControls`).
        if let cornerControls {
            TodayCornerToolbarItems(controls: cornerControls)
        }

        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                let prev = previousSchoolDaySync(before: viewModel.date)
                viewModel.date = AppCalendar.startOfDay(prev)
            } label: { Image(systemName: "chevron.left") }
            .accessibilityLabel("Previous School Day")

            todayButton

            Button {
                let next = nextSchoolDaySync(after: viewModel.date)
                viewModel.date = AppCalendar.startOfDay(next)
            } label: { Image(systemName: "chevron.right") }
            .accessibilityLabel("Next School Day")
        }

        ToolbarSpacer(.fixed, placement: .topBarTrailing)

        ToolbarItem(placement: .topBarTrailing) {
            goToDateButton
        }

        ToolbarItem(placement: .topBarTrailing) {
            printTomorrowButton
        }

        ToolbarSpacer(.fixed, placement: .topBarTrailing)

        ToolbarItem(placement: .topBarTrailing) {
            toolbarPlusMenu
        }
    }

    #endif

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
        reloadDerivedCounts()
        // Await the sync — cancellation propagates automatically when view disappears
        await calendarSync
    }

    /// Recomputes counts that drive the day-aware cards (needs-lesson) when
    /// something they read has moved. Called on appear, refresh, and date
    /// change; pull to refresh passes `force`.
    func reloadDerivedCounts(force: Bool = false) {
        viewModel.reloadDerivedCountsIfNeeded(calendar: calendar, force: force)
    }

    private func handleScenePhaseChange(_ newPhase: ScenePhase) {
        switch newPhase {
        case .active:
            // Resume syncs when app becomes active
            Task {
                await syncCalendarEvents()
            }
        case .inactive, .background:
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
            return
        }

        reloadDerivedCounts()
    }

    private func syncCalendarEvents() async {
        await eventKitSync.syncCalendarEvents()
    }

    /// Today's Calendar work, through this classroom's service.
    var eventKitSync: TodayEventKitSync {
        TodayEventKitSync(dependencies: dependencies)
    }
}
