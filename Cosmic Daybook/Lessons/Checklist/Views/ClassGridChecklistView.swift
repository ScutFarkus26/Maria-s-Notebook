//
//  ClassGridChecklistView.swift
//  Cosmic Daybook
//
//  Created by Danny De Berry on 12/22/25.
//
//  The Class Grid's Checklist view (once its own Checklist screen): an area's
//  lessons against the class, a mark per cell, and every tool it had. The area
//  menu, the search and the children filter belong to the Class Grid
//  (`ClassGridScope`) and carry across its views; this view follows them and
//  tells them when it moves itself (a deep link, an area's matches).
//

import Combine
import SwiftUI
import CoreData

struct ClassGridChecklistView: View {
    @Environment(\.managedObjectContext) var viewContext
    @Environment(\.appRouter) private var appRouter
    @Environment(SaveCoordinator.self) private var saveCoordinator
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @State var viewModel = ClassAreaChecklistViewModel()
    @State var didFinishInitialLoad = false
    /// The new-work sheet: from the card's Assign Work, or the selection's Add Work.
    @State var workTarget: ChecklistWorkTarget?
    /// The present-a-lesson sheet, for a draft made from the card or the selection.
    @State var presentationTarget: ChecklistPresentationTarget?
    /// The pointer's row and column, read only by the tints and the names it emphasizes.
    @State var hover = ChecklistHoverState()
    /// The grid's visible width, so the lesson column can narrow to fit the class.
    @State var gridViewportWidth: CGFloat = 0
    /// The plain keys work while the grid has focus (+Keyboard).
    @FocusState var isGridFocused: Bool
    /// The selection a drag started from, while the drag lasts (+Selection).
    @State var dragBase: Set<CellIdentifier>?
    /// A pick from "Jump to sequence", for the grid to scroll to.
    @State var sequenceJump: ChecklistSequenceJump?
    /// The grid's visible height, read once per resize, to land a jumped-to band just
    /// under the pinned header rather than behind it.
    @State var gridViewportHeight: CGFloat = 0
    /// Each child's current Up next strands in the area (filing keys), for the
    /// strand rows' rings.
    @State var currentStrands: [UUID: Set<String>] = [:]

    @Environment(ClassGridScope.self) var scope

    /// The Mac and a regular-width iPad get the dense layout, the toolbar's tools and
    /// the Class column; an iPhone gets 44-pt columns and Select.
    var usesRegularLayout: Bool {
        #if os(macOS)
        true
        #else
        horizontalSizeClass == .regular
        #endif
    }

    /// On the Mac and iPad the lesson column narrows (to 200 pt) so the whole class and the
    /// Class column fit the window: 22 children fit 1180 pt.
    var metrics: ChecklistGridMetrics {
        usesRegularLayout
            ? ChecklistGridMetrics.regular.fitted(toWidth: gridViewportWidth, studentCount: viewModel.students.count)
            : .compact
    }

    var body: some View {
        page
            .onAppear {
                // The area the Class Grid shows (the one picked in any view, else the
                // Checklist's last), before loading so loadData uses it.
                let area = scope.checklistAreaToShow
                if !area.isEmpty { viewModel.selectedArea = area }
                viewModel.studentFilterIDs = scope.childFilterIDs
                // The lens it had before another view showed.
                viewModel.lens = scope.checklistLens
                // Its saves raise the app's "Couldn't Save" alert.
                viewModel.saveCoordinator = saveCoordinator
                // Single load: fetches students, lessons, and builds matrix once
                viewModel.loadData(context: viewContext)
                viewModel.applyVisibilityFilter(context: viewContext)
                foldAreaFirstTime()
                takeScopeSearch()
                scope.checklistDidShow(area: viewModel.selectedArea)
                didFinishInitialLoad = true
                takePendingSequenceJump()
            }
            .onChange(of: viewModel.pendingSequenceJump) { _, _ in
                takePendingSequenceJump()
            }
            .onChange(of: viewModel.lens) { _, lens in
                if scope.checklistLens != lens { scope.checklistLens = lens }
            }
            // The lens picker sits in the Record tab's title row.
            .onChange(of: scope.checklistLens) { _, lens in
                if viewModel.lens != lens { viewModel.lens = lens }
            }
            .onChange(of: viewModel.readyTotal, initial: true) { _, total in
                if scope.readyCount != total { scope.readyCount = total }
            }
            .task(id: viewModel.selectedArea) { loadCurrentStrands() }
            .onReceive(
                NotificationCenter.default.publisher(for: NSManagedObjectContext.didSaveObjectIDsNotification)
                    .receive(on: RunLoop.main)
            ) {
                note in
                if Self.touchesStrandPicks(note) { loadCurrentStrands() }
            }
            .sheet(item: $workTarget) { target in
                QuickNewWorkItemSheet(
                    preSelectedLessonID: target.lessonID,
                    preSelectedStudentIDs: target.studentIDs
                )
                .onDisappear { finishSheet(fromSelection: target.fromSelection) }
            }
            .sheet(item: $presentationTarget) { target in
                PresentationDetailView(lessonAssignment: target.assignment) { presentationTarget = nil }
                    .studentDetailSheetSizing()
                    .onDisappear { finishPresentation(target) }
            }
            .modifier(ChecklistClearConfirmation(
                viewModel: viewModel, context: viewContext, afterClosingCard: afterClosingCard
            ))
            .modifier(ChecklistRemovalConfirmation(
                viewModel: viewModel, context: viewContext, afterClosingCard: afterClosingCard
            ))
            // A request that arrives while the checklist is already on screen never
            // reaches loadData, which only runs on first appearance.
            .onChange(of: appRouter.checklistLessonRequest) { _, request in
                guard let request else { return }
                _ = appRouter.consumeChecklistLessonRequest()
                viewModel.focusLesson(request.lessonID, area: request.area, context: viewContext)
            }
            // Likewise "View Class Progress" while the grid is up: switching the
            // area reloads through `onChange(of: selectedArea)`, and the jump
            // waits for the band to draw.
            .onChange(of: appRouter.checklistFilterArea) { _, area in
                guard area != nil, didFinishInitialLoad else { return }
                let sequence = viewModel.consumeDeepLink(from: appRouter)
                viewModel.applyFilters()
                if let sequence { sequenceJump = ChecklistSequenceJump(sequence: sequence) }
            }
            .onChange(of: viewModel.selectedArea) { _, newValue in
                // Skip during initial load — loadData already built the matrix
                guard didFinishInitialLoad else { return }
                viewModel.refreshMatrix(context: viewContext)
                scope.checklistDidShow(area: newValue)
                foldAreaFirstTime()
            }
            // The Class Grid's area menu.
            .onChange(of: scope.area) { _, area in
                guard let area, !area.isEmpty, area != viewModel.selectedArea else { return }
                viewModel.selectedArea = area
            }
            // The children filter, both ways: the Class Grid's button, and the
            // Checklist's own chips and Clear.
            .onChange(of: scope.childFilterIDs) { _, ids in
                if viewModel.studentFilterIDs != ids { viewModel.studentFilterIDs = ids }
            }
            .onChange(of: viewModel.studentFilterIDs) { _, ids in
                viewModel.applyFilters()
                if scope.childFilterIDs != ids { scope.childFilterIDs = ids }
            }
            // The search, both ways: the Class Grid's field waits for typing to pause
            // before the grid re-filters; the Checklist's Clear empties the field.
            .task(id: scope.searchText) {
                guard didFinishInitialLoad, scope.searchText != viewModel.lessonQuery else { return }
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                viewModel.lessonQuery = scope.searchText
                viewModel.applyLessonQuery(scope.searchText, context: viewContext)
            }
            .onChange(of: viewModel.lessonQuery) { _, query in
                if scope.searchText != query { scope.searchText = query }
            }
            // Changes synced in from another device; onAppear already reloads on return.
            .onReceiveWhenVisible(Self.remoteRecordChanges(), catchUpOnAppear: false) {
                guard didFinishInitialLoad else { return }
                viewModel.refreshMatrix(context: viewContext)
            }
            // A sub-area moved on another device; onAppear already reloads on return.
            .onReceiveWhenVisible(FilterOrderStore.remoteSequenceOrderChanges(), catchUpOnAppear: false) {
                guard didFinishInitialLoad else { return }
                viewModel.reloadSequenceOrder()
            }
    }

    /// The search the Class Grid carries in, applied once the area has loaded; a deep
    /// link that cleared the search clears the field instead.
    private func takeScopeSearch() {
        let deepLinked = viewModel.focusedLessonID != nil || viewModel.pendingSequenceJump != nil
        if deepLinked {
            if !scope.searchText.isEmpty { scope.searchText = "" }
        } else if !scope.searchText.isEmpty {
            viewModel.lessonQuery = scope.searchText
            viewModel.applyLessonQuery(scope.searchText, context: viewContext)
        }
    }

    @ViewBuilder
    private var page: some View {
        if usesRegularLayout {
            regularPage
        } else {
            compactPage
        }
    }

    /// iPhone: Select and the lens in the navigation bar, the grid under the Class
    /// Grid's area menu, search and tabs, and the active filters' row over it.
    private var compactPage: some View {
        VStack(spacing: 0) {
            if let summary = viewModel.filterSummary {
                activeFiltersRow(summary: summary)
                Divider()
            }
            checklistBody
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button(viewModel.isSelectionMode ? "Done" : "Select") {
                    withAnimation(.snappy(duration: 0.2)) {
                        if viewModel.isSelectionMode {
                            viewModel.clearSelection()
                        } else {
                            viewModel.isEditModeActive = true
                        }
                    }
                }
                ChecklistLensMenu(lens: $viewModel.lens, readyCount: viewModel.readyTotal)
            }
        }
    }

    /// The selection bar, the grid and its key, or the empty state. Both layouts: the iPhone's
    /// selection bar sits on top, the Mac and iPad's floats over the grid's foot.
    var checklistBody: some View {
        VStack(spacing: 0) {
            if viewModel.isSelectionMode && !usesRegularLayout {
                batchActionsToolbar
                Divider()
            }

            if !viewModel.visibleSequences.isEmpty {
                grid
                    .overlay(alignment: .bottom) {
                        if usesRegularLayout && !viewModel.selectedCells.isEmpty {
                            floatingSelectionBar
                                .padding(.horizontal, 16)
                                .padding(.bottom, 14)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .animation(.snappy(duration: 0.2), value: viewModel.selectedCells.isEmpty)
                Divider()
                ChecklistStatusBar(
                    counts: viewModel.statusCounts,
                    lessonCount: viewModel.visibleLessons.count,
                    studentCount: viewModel.students.count,
                    lens: viewModel.lens
                )
            } else if didFinishInitialLoad {
                emptyState
            } else {
                // Body runs before onAppear; don't flash "no lessons" at a grid that
                // simply hasn't loaded yet.
                Spacer()
            }
        }
    }
}

// MARK: - Batch Actions Toolbar

extension ClassGridChecklistView {
    var batchActionsToolbar: some View {
        HStack(spacing: 12) {
            Text("\(viewModel.selectedCells.count) selected")
                .font(.system(.subheadline, design: .rounded).weight(.medium))
                .foregroundStyle(.secondary)

            Spacer()

            Button {
                viewModel.batchAddToInbox(context: viewContext)
            } label: {
                Label("Add to Inbox", systemImage: "tray")
            }
            .buttonStyle(.bordered)

            Button {
                viewModel.batchMarkPresented(context: viewContext)
            } label: {
                Label("Presented", systemImage: "checkmark")
            }
            .buttonStyle(.bordered)

            Button {
                viewModel.batchMarkPreviouslyPresented(context: viewContext)
            } label: {
                Label("Prev. Presented", systemImage: "clock.badge.checkmark")
            }
            .buttonStyle(.bordered)

            Button {
                viewModel.batchMarkProficient(context: viewContext)
            } label: {
                Label("Mastered", systemImage: "checkmark.circle.fill")
            }
            .buttonStyle(.bordered)
            .tint(.green)

            if viewModel.selectedCellsSameLessonID != nil {
                Button {
                    performSelectionAction(.addWork)
                } label: {
                    Label("Add Work", systemImage: "pencil.and.list.clipboard")
                }
                .buttonStyle(.bordered)
                .tint(.orange)
            }

            Button {
                viewModel.requestBatchClear(context: viewContext)
            } label: {
                Label("Clear", systemImage: "xmark.circle")
            }
            .buttonStyle(.bordered)
            .tint(.red)

            Button {
                viewModel.clearSelection()
            } label: {
                Text("Done")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(UIConstants.OpacityConstants.hint))
    }

    // MARK: - Strand rows (Whole class › Record)

    /// Strands start folded to their summary rows (2026-12-12): the first
    /// time an area shows, every band folds; after that the guide's folds stay.
    func foldAreaFirstTime() {
        let key = ChecklistCollapsedSequences.key(for: viewModel.selectedArea)
        guard !key.isEmpty else { return }
        var seen = Set(UserDefaults.standard.stringArray(forKey: UserDefaultsKeys.checklistFoldedAreas) ?? [])
        guard seen.insert(key).inserted else { return }
        UserDefaults.standard.set(seen.sorted(), forKey: UserDefaultsKeys.checklistFoldedAreas)
        viewModel.setAllSequencesCollapsed(true)
    }

    func loadCurrentStrands() {
        let current = ClassGridStrandPicks.current(area: viewModel.selectedArea, in: viewContext)
        currentStrands = current.strands.mapValues { Set($0.map(ChecklistCollapsedSequences.key(for:))) }
    }

    /// A strand pick was saved (Today's strand picker, Claude's `set_strand`).
    nonisolated static func touchesStrandPicks(_ notification: Notification) -> Bool {
        for key in [NSInsertedObjectIDsKey, NSUpdatedObjectIDsKey, NSDeletedObjectIDsKey] {
            guard let ids = notification.userInfo?[key] as? Set<NSManagedObjectID> else { continue }
            if ids.contains(where: { $0.entity.name == "StrandPick" }) { return true }
        }
        return false
    }

}
