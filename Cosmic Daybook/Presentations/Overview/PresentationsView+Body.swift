import Combine
import OSLog
import SwiftUI
import CoreData

// MARK: - Body & Layout

extension PresentationsView {

    /// What this screen reloads for. Pinned rather than the history
    /// processor's whole set, which also carries year-plan entries and recall
    /// checks. Readiness reads work participants (a child's part of shared
    /// work), sub-area rules and record rows (mastery marks) too, so a change
    /// to any of them redraws Ready and Brewing (bug hunt 2026-11-03 #5, #6).
    static let watchedEntityNames: Set<String> = [
        "LessonAssignment", "Lesson", "Student", "WorkModel", "WorkParticipantEntity",
        "LessonSequenceSettings", "LessonPresentation",
        "AttendanceRecord", "AttendanceDayLock", "AttendanceEmailSend", "AttendanceEmailSettings"
    ]

    var body: some View {
        planContent
        .task {
            if let embeddedSearchText {
                filterState.updateSearchText(embeddedSearchText)
            }
            updateViewModel()

            syncInboxOrderWithCurrentBase()
            revealFocusedPresentationIfNeeded()
        }
        .onPresentationDataChange(of: Self.watchedEntityNames, in: viewContext) { touched in
            pendingChangeToken &+= 1
            if touched.contains("LessonAssignment") {
                pendingAssignmentChangeToken &+= 1
            }
        }
        // A day closed or opened: Overdue counts school days.
        .onReceive(NotificationCenter.default.publisher(for: .schoolDayDataDidChange)) { _ in
            pendingChangeToken &+= 1
        }
        // Hidden (a TabView keeps this tab alive) the tokens hold still; the
        // `.task` above reloads the view model and resyncs on reappear.
        .onChangeWhenVisible(of: pendingChangeToken, catchUpOnAppear: false) {
            changeToken = pendingChangeToken
        }
        .onChangeWhenVisible(of: pendingAssignmentChangeToken, catchUpOnAppear: false) {
            assignmentChangeToken = pendingAssignmentChangeToken
        }
        .onChange(of: viewModelDependencies) { old, new in
            if old.assignmentChangeToken != new.assignmentChangeToken {
                syncInboxOrderWithCurrentBase()
                revealFocusedPresentationIfNeeded()
            }

            // Debounce the heavy fetch path: a CloudKit import that
            // touches several entities can bump the change token several
            // times back-to-back. Collapse them into a single reload
            // 200ms after the last change.
            dependencyDebounceTask?.cancel()
            dependencyDebounceTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled else { return }
                updateViewModel()
            }
        }
        // Memory pressure drops the view model's cached object graph. If this
        // screen is on-screen when that happens, refetch immediately so the user
        // never sees the list blank out; an off-screen instance refills from its
        // own `.task` the next time it appears (a Mac window nobody can see,
        // once it can be seen again), instead of undoing the release while
        // another tab is on screen.
        .onReceiveWhenVisible(
            NotificationCenter.default.publisher(for: .memoryPressureDetected),
            catchUpOnAppear: false
        ) {
            updateViewModel()
        }
        .onChange(of: embeddedSearchText) { _, newValue in
            guard let newValue else { return }
            filterState.updateSearchText(newValue)
        }
        .onChange(of: focusedPresentationID) { _, _ in
            revealFocusedPresentationIfNeeded()
        }
        #if os(macOS)
        .onChange(of: coordinator.activeSheet?.id) { _, _ in
            openPresentationWindowIfNeeded()
        }
        #endif
        .sheet(item: activeModalSheet) { sheet in
            sheetContent(sheet)
        }
    }

    /// What each coordinator sheet puts on screen.
    @ViewBuilder
    private func sheetContent(_ sheet: PresentationsCoordinator.Sheet) -> some View {
        switch sheet {
        case .lessonAssignmentDetail(let la):
            PresentationDetailView(lessonAssignment: la) {
                coordinator.dismissSheet()
            }
            #if os(macOS)
            .presentationSizingFitted()
            #else
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            #endif

        case .schedulePresentationFor(let lesson):
            SchedulePresentationSheet(
                lesson: lesson,
                onPlan: { studentIDs, purpose in
                    planPresentation(for: lesson, studentIDs: studentIDs, purpose: purpose)
                    coordinator.dismissSheet()
                },
                onCancel: { coordinator.dismissSheet() }
            )

        case .consolidatePresentations(let lessonID):
            ConsolidatePresentationsSheet(lessonID: lessonID, onDismiss: { coordinator.dismissSheet() })
            #if os(macOS)
            .presentationSizingFitted()
            #else
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            #endif
        }
    }

    private var activeModalSheet: Binding<PresentationsCoordinator.Sheet?> {
        Binding {
            #if os(macOS)
            if case .lessonAssignmentDetail = coordinator.activeSheet {
                return nil
            }
            #endif
            return coordinator.activeSheet
        } set: { newValue in
            coordinator.activeSheet = newValue
        }
    }

    #if os(macOS)
    private func openPresentationWindowIfNeeded() {
        guard case .lessonAssignmentDetail(let lessonAssignment) = coordinator.activeSheet,
              let id = lessonAssignment.id else {
            return
        }
        openWindow(id: "PresentationDetailWindow", value: id)
        coordinator.dismissSheet()
    }
    #endif

    /// Files the draft the schedule sheet asked for, with the reason when the
    /// children on it already have the lesson, leaving off any child already
    /// waiting for it (bug hunt 2026-10-12, #32). When every child already
    /// is, says so, and says when a chosen reason wasn't added.
    private func planPresentation(
        for lesson: CDLesson, studentIDs: Set<UUID>, purpose: RepeatPurpose?
    ) {
        guard let result = PresentationPlanner.planOrReuse(
            lesson: lesson, studentIDs: studentIDs, purpose: purpose, in: viewContext
        ) else { return }
        guard result.isNew else {
            ToastService.shared.show(
                PresentationPlanner.alreadyPlannedMessage(purpose: purpose), type: .info, duration: 4
            )
            return
        }
        saveCoordinator.save(viewContext, reason: "Plan presentation")
    }

    /// The Upcoming pane of the Lessons & Work workspace: what is ready to
    /// present, what is on the calendar, and who has been waiting longest.
    private var planContent: some View {
        VStack(spacing: 0) {
            HStack(spacing: AppTheme.Spacing.compact) {
                Label("Ready to Present", systemImage: "tray.full")
                    .font(.headline)
                studentFilterChip
                Spacer()
            }
            .padding(.horizontal, AppTheme.Spacing.medium)
            .padding(.vertical, AppTheme.Spacing.small)

            Divider()

            destinationContent
        }
    }

    /// Only one destination remains: the presentations that are ready to give.
    /// Which child they are for is chosen in the rail beside this view, not by
    /// switching away from it.
    private var destinationContent: some View {
        ReadyToPresentSection(
            viewModel: viewModel,
            blockingResults: viewModel.blockingResults,
            coordinator: coordinator,
            filterState: filterState,
            focusedLessonID: focusedPresentationID,
            selection: selection
        )
    }

    /// Selecting a child in the rail silently narrows this list, so the filter
    /// has to be visible and clearable from the list it is narrowing.
    @ViewBuilder
    private var studentFilterChip: some View {
        if let id = coordinator.selectedStudentFilter,
           let student = viewModel.cachedStudents.first(where: { $0.id == id }) {
            Button {
                coordinator.clearStudentFilter()
            } label: {
                HStack(spacing: AppTheme.Spacing.xsmall) {
                    Text("for \(student.shortName)")
                        .font(AppTheme.ScaledFont.captionSemibold)
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                }
                .padding(.horizontal, AppTheme.Spacing.small)
                .padding(.vertical, AppTheme.Spacing.xxsmall)
                .capsuleFill(Color.accentColor.opacity(UIConstants.OpacityConstants.accent))
            }
            .buttonStyle(.plain)
            .help("Show lessons for every child")
            .accessibilityLabel("Showing lessons for \(student.shortName). Clear filter.")
        }
    }

    private func revealFocusedPresentationIfNeeded() {
        guard let focusedPresentationID else { return }
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(format: "id == %@", focusedPresentationID as CVarArg)
        request.fetchLimit = 1
        // Before the view model's first load nothing is known to be brewing;
        // the section moves a brewing deep link to Brewing once it is.
        guard let assignment = viewContext.safeFetch(request).first,
              let chip = PresentationsView.chipRevealing(
                  isPresented: assignment.isPresented,
                  scheduledFor: assignment.scheduledFor,
                  isBrewing: viewModel.blockedLessons.contains { $0.id == focusedPresentationID }
              ) else {
            return
        }
        // A prior chip or student filter can hide an otherwise valid deep link.
        filterState.selectedChip = chip
        coordinator.clearStudentFilter()
    }

    // MARK: - Helpers

    private func updateViewModel() {
        viewModel.update(
            viewContext: viewContext,
            calendar: calendar,
            inboxOrderRaw: inboxOrderRaw,
            showTestStudents: testStudents.show,
            testStudentNamesRaw: testStudents.namesRaw,
            lessons: dependencies.lessonCatalog.all,
            students: dependencies.roster.all
        )
    }

    private func syncInboxOrderWithCurrentBase() {
        let draftRaw = LessonAssignmentState.draft.rawValue
        let descriptor = CDFetchRequest(CDLessonAssignment.self)
        descriptor.predicate = NSPredicate(format: "stateRaw == %@", draftRaw as CVarArg)
        let base: [CDLessonAssignment]
        do {
            base = try viewContext.fetch(descriptor)
        } catch {
            Self.logger.warning("Failed to fetch unscheduled lessons: \(error)")
            base = []
        }
        // Sets for the membership tests: both used to be linear scans inside a
        // filter, quadratic in the number of drafts.
        let baseIDs = Set(base.compactMap(\.id))
        var order = InboxOrderStore.parse(inboxOrderRaw).filter { baseIDs.contains($0) }
        let ordered = Set(order)
        let missing = base
            .filter { guard let id = $0.id else { return false }; return !ordered.contains(id) }
            .sorted { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }
            .compactMap(\.id)
        order.append(contentsOf: missing)
        let serialized = InboxOrderStore.serialize(order)
        // Writing the same string still notifies every @AppStorage reader.
        if serialized != inboxOrderRaw {
            inboxOrderRaw = serialized
        }
    }

}
