// Cosmic Daybook/Lessons/Library/LessonsRootView.swift
//
// Split into multiple files for maintainability:
// - LessonsRootView.swift (this file) - Main view structure and body
// - LessonsRootViewPanes.swift - Column panes (areas, lessons, detail)
// - LessonsRootViewReordering.swift - Reordering logic for groups and lessons

import SwiftUI
import CoreData

// MARK: - Supporting Types

/// Top-level grouping spine for the scope-and-sequence Map.
enum MapSpine: String, CaseIterable, Identifiable {
    case area = "Area"
    case greatLesson = "Great Lesson"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .area: return "books.vertical"
        case .greatLesson: return "sparkles"
        }
    }
}

/// Identifies one (area, sequence) thread in the scope-and-sequence map.
/// An empty `sequence` string represents the synthetic "ungrouped" bucket;
/// `displayName` resolves it to "Other" for UI.
struct ThreadKey: Hashable, Identifiable {
    let area: String
    let sequence: String

    var id: String { "\(area)||\(sequence)" }

    var displayName: String {
        sequence.trimmed().isEmpty ? "Other" : sequence
    }
}

struct SequenceRulesItem: Identifiable {
    let id = UUID()
    let area: String
    let sequence: String
}

/// Drives the Add Lesson sheet. `source` carries the "insert after" lesson when entry
/// came from a pill's context menu (otherwise nil for a plain "Add Lesson" action).
struct AddLessonContext: Identifiable {
    let id = UUID()
    let source: CDLesson?
    /// Starting area and sequence when no `source` gives them (a router New Lesson request).
    var defaultArea: String?
    var defaultSequence: String?
    var startingSequence: String? { source?.sequence ?? defaultSequence }
    func startingArea(orElse fallback: String?) -> String? { source?.area ?? defaultArea ?? fallback }
}

// MARK: - LessonsRootView

struct LessonsRootView: View {
    // MARK: - Environment
    @Environment(\.managedObjectContext) var viewContext
    @Environment(\.appRouter) var appRouter
    @Environment(\.windowCreateRequests) var windowCreateRequests
    @Environment(SaveCoordinator.self) var saveCoordinator
    @Environment(\.dependencies) var dependencies

    // MARK: - Data
    /// Every lesson, in area, sort-index, order-in-sequence order: the workspace's
    /// lesson catalog, which already holds the table live, rather than a second
    /// fetch of it.
    var lessons: [CDLesson] {
        dependencies.lessonCatalog.sortedByAreaSortIndexAndOrder
    }

    // MARK: - UI State
    @State var filterState = LessonsFilterState()

    // MARK: - Scene Storage
    @SceneStorage("Lessons.selectedArea") var selectedAreaRaw: String = ""
    @SceneStorage("Lessons.searchText") var searchTextRaw: String = ""
    @SceneStorage("Lessons.detailPaneWidth") var detailPaneWidth: Double = 520
    @SceneStorage("Lessons.showingParshas") var showingParshas: Bool = false
    @AppStorage(UserDefaultsKeys.lessonsMapSpine) var mapSpineRaw: String = MapSpine.area.rawValue

    static let detailPaneMinWidth: CGFloat = 440
    static let detailPaneMaxWidth: CGFloat = 720

    // MARK: - Sheet State
    @State var lessonToSchedule: CDLesson?
    @State var sequenceRulesItem: SequenceRulesItem?
    @State var selectedLessonDetail: CDLesson?
    @State var showingBulkEntry = false
    /// Non-nil ⇒ the Add Lesson sheet is presented. Using `.sheet(item:)` guarantees the
    /// source lesson (when present) is captured before the sheet content evaluates,
    /// which is why this isn't split into a separate `Bool` + `CDLesson?` pair.
    @State var addLessonContext: AddLessonContext?

    // MARK: - Editing State
    @State var isEditingMap: Bool = false
    /// Why a drag to another sub-area was refused (it has a lesson by that name).
    @State var moveRefusal: String?

    // MARK: - Reordering State
    @State var detailPaneDragStartWidth: CGFloat?

    @State var reorderableSequences: [String] = []

    // MARK: - Map Mode State
    @State var focusedThread: ThreadKey?
    /// The map's sections, kept from pass to pass until the lessons, area, spine
    /// or saved order they were built from changes.
    @State var mapLayoutMemo = MapLayoutMemo()

    // MARK: - Presentation History State
    @State var statusCounts: [UUID: Int]?

    // MARK: - Lessons For Area
    /// The filtered, ordered lessons the map shows. Held in state and
    /// re-derived on its real inputs (filters, debounced search, area, parsha
    /// mode) and on any change to a lesson, instead of re-fetching on every
    /// read — it was read three times per body pass and as a `.task(id:)` key.
    @State var lessonsForArea: [CDLesson] = []

    // MARK: - Migration

    #if os(iOS)
    @State var editMode: EditMode = .inactive
    #endif

    // MARK: - Helper
    let helper = LessonsViewModel()

    // MARK: - Computed Properties

    var selectedArea: String? {
        filterState.selectedArea
    }

    var groupsForSelectedArea: [String] {
        guard let area = selectedArea, !area.trimmed().isEmpty else { return [] }
        return helper.groups(for: area, lessons: lessons)
    }

    /// What `computeLessonsForArea()` depends on besides the lessons themselves.
    struct LessonsForAreaInputs: Equatable {
        let showingParshas: Bool
        let sourceFilter: LessonSource?
        let personalKindFilter: PersonalLessonKind?
        let formatFilter: LessonFormat?
        let debouncedSearchText: String
        let selectedArea: String?
    }

    var lessonsForAreaInputs: LessonsForAreaInputs {
        LessonsForAreaInputs(
            showingParshas: showingParshas,
            sourceFilter: filterState.sourceFilter,
            personalKindFilter: filterState.personalKindFilter,
            formatFilter: filterState.formatFilter,
            debouncedSearchText: filterState.debouncedSearchText,
            selectedArea: filterState.selectedArea
        )
    }

    /// Re-derives `lessonsForArea`. Body readers use the stored value; the
    /// reorder actions call `computeLessonsForArea()` directly so they always
    /// act on a fresh read, exactly as before.
    func refreshLessonsForArea() {
        let fresh = computeLessonsForArea()
        if fresh != lessonsForArea { lessonsForArea = fresh }
    }

    /// Runs a fetch (and, in search mode, a scan of every write-up), so body
    /// code reads the stored `lessonsForArea` instead of calling this.
    func computeLessonsForArea() -> [CDLesson] {
        // Parshas mode renders its own view (ParshaBrowseView); skip the fetch entirely.
        if showingParshas { return [] }
        let hasSearchText = !filterState.debouncedSearchText.trimmed().isEmpty
        // DEDUPLICATION: CloudKit sync can create duplicate records with the same ID.
        // Use uniqueByID to prevent SwiftUI crash on "Duplicate values for key"
        return helper.filteredLessons(
            viewContext: viewContext,
            sourceFilter: filterState.sourceFilter,
            personalKindFilter: filterState.personalKindFilter,
            formatFilter: filterState.formatFilter,
            searchText: filterState.debouncedSearchText,
            selectedArea: hasSearchText ? nil : filterState.selectedArea,
            selectedSequence: nil,
            allLessons: lessons
        ).uniqueByID
    }

    var mapSpine: MapSpine {
        MapSpine(rawValue: mapSpineRaw) ?? .area
    }

    var canReorder: Bool {
        filterState.debouncedSearchText.trimmed().isEmpty
    }

    var canShowEditMapButton: Bool {
        filterState.debouncedSearchText.trimmed().isEmpty && !showingParshas
    }

    // MARK: - Body

    var body: some View {
        // Any lesson change re-renders the screen, as the fetch request `lessons`
        // replaced did: the map's pills read their lessons' names off the rows.
        // swiftlint:disable:next redundant_discardable_let
        let _ = dependencies.lessonCatalog.version
        lessonsLiveLayout
        // Show in Album's page, beside the screen (on its root, see `albumPagePanel`).
        .albumPagePanel(Binding(get: { appRouter.albumPanelPage }, set: { appRouter.albumPanelPage = $0 }))
        .sheet(item: $lessonToSchedule) { lesson in lessonScheduleSheet(lesson) }
        .sheet(item: $sequenceRulesItem) { item in
            SequenceRulesSheet(area: item.area, sequence: item.sequence)
        }
        .sheet(item: $addLessonContext) { context in
            AddLessonView(
                defaultArea: context.startingArea(orElse: selectedArea),
                defaultSequence: context.startingSequence,
                defaultSection: context.source?.section,
                onLessonCreated: { newLesson in
                    if let source = context.source {
                        insertLessonAfter(newLesson: newLesson, after: source)
                    }
                }
            )
        }
        .sheet(isPresented: $showingBulkEntry) { BulkLessonsEntryView(defaultArea: selectedArea) }
        .alert(
            AppErrorMessages.Lessons.alreadyFiledTitle,
            isPresented: Binding(get: { moveRefusal != nil }, set: { if !$0 { moveRefusal = nil } }),
            presenting: moveRefusal
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { refusal in
            Text(refusal)
        }
    }

    /// The layout with its loading, refresh and request hooks. Split from
    /// `body`, whose single modifier chain took over a second to type-check.
    private var lessonsLiveLayout: some View {
        lessonsMainLayout
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .adaptiveAnimation(.spring(response: 0.3, dampingFraction: 0.85), value: selectedLessonDetail?.id)
        #if os(iOS)
        .environment(\.editMode, $editMode)
        #endif
        .task { await handleInitialLoad() }
        .task { openPendingLesson(); openNewLessonRequest() }
        .onChange(of: appRouter.pendingLessonID) { openPendingLesson() }
        .onChange(of: appRouter.navigationDestination) { openNewLessonRequest() }
        .onChange(of: windowCreateRequests?.pending) { openNewLessonRequest() }
        .onAppear { refreshLessonsForArea() }
        .onChange(of: lessonsForAreaInputs) { refreshLessonsForArea() }
        // Only while on screen: a TabView keeps this tab alive behind the
        // others, and `.onAppear` above re-derives the list when it is back.
        .onPresentationDataChangeWhenVisible(of: ["Lesson"], in: viewContext, catchUpOnAppear: false) {
            refreshLessonsForArea()
        }
        // A sub-area moved on another device: the map and its lists read the new order.
        .onReceiveWhenVisible(FilterOrderStore.remoteSequenceOrderChanges(), catchUpOnAppear: false) {
            // A strand's new place arrives as a record; the map's layout reads the revision.
            FilterOrderStore.resetCache()
            syncReorderableSequences()
            refreshLessonsForArea()
        }
        .task(id: lessonsForArea.compactMap(\.id)) { await fetchPresentationHistory() }
        .onChange(of: filterState.selectedArea) { _, newValue in handleAreaChange(newValue) }
        .onChange(of: filterState.searchText) { _, newValue in handleSearchTextChange(newValue) }
    }

    private func lessonScheduleSheet(_ lesson: CDLesson) -> some View {
        SchedulePresentationSheet(
            lesson: lesson,
            onPlan: { studentIDs, purpose in
                planPresentation(for: lesson, studentIDs: studentIDs, purpose: purpose)
            },
            onCancel: { lessonToSchedule = nil }
        )
    }

    private func handleSearchTextChange(_ newValue: String) {
        Task {
            searchTextRaw = newValue
        }
    }

    private var lessonsMainLayout: some View {
        VStack(spacing: 0) {
            #if os(iOS)
            ViewHeader(title: "Lessons") { headerTrailingControls }
            Divider()
            #endif
            HStack(spacing: 0) {
                lessonsContentColumn
                    .frame(maxWidth: .infinity)

                if let selectedLesson = selectedLessonDetail {
                    resizableDetailDivider
                    lessonDetailPane(lesson: selectedLesson)
                        .frame(width: CGFloat(detailPaneWidth))
                        .transition(.move(edge: .trailing))
                }
            }
        }
        .navigationTitle("Lessons")
        #if os(macOS)
        .searchable(text: $filterState.searchText, placement: .toolbar, prompt: "Search lessons")
        .toolbar { lessonsToolbarContent }
        #endif
    }

    /// Vertical divider that resizes the detail pane when dragged.
    private var resizableDetailDivider: some View {
        Rectangle()
            .fill(Color.clear)
            .overlay(Divider())
            .frame(width: 6)
            .contentShape(Rectangle())
            #if os(macOS)
            .onHover { hovering in
                if hovering {
                    NSCursor.resizeLeftRight.push()
                } else {
                    NSCursor.pop()
                }
            }
            #endif
            .gesture(detailDividerDragGesture)
    }

    private var detailDividerDragGesture: some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                if detailPaneDragStartWidth == nil {
                    detailPaneDragStartWidth = CGFloat(detailPaneWidth)
                }
                let start = detailPaneDragStartWidth ?? CGFloat(detailPaneWidth)
                let raw = start - value.translation.width
                let clamped = min(Self.detailPaneMaxWidth, max(Self.detailPaneMinWidth, raw))
                detailPaneWidth = Double(clamped)
            }
            .onEnded { _ in detailPaneDragStartWidth = nil }
    }

    // MARK: - Event Handlers

    private func handleInitialLoad() async {
        if filterState.selectedArea == nil && !selectedAreaRaw.trimmed().isEmpty {
            filterState.selectedArea = selectedAreaRaw
        }
        if filterState.searchText.isEmpty && !searchTextRaw.isEmpty {
            filterState.searchText = searchTextRaw
        }
    }

    private func handleAreaChange(_ newValue: String?) {
        Task {
            selectedAreaRaw = newValue ?? ""
            isEditingMap = false
            // Preserve the drilled-in thread when this area change is a side-effect of
            // selecting it: onSelectThread / locateLessonInMap set `selectedArea`
            // alongside `focusedThread`, and clearing the focus here would bounce the
            // user back to the area instead of opening the sequence they tapped.
            // Only drop the focus when the area genuinely changed away from it.
            if focusedThread?.area != newValue {
                focusedThread = nil
            }
            syncReorderableSequences()
        }
    }

    // MARK: - Presentation History

    private func fetchPresentationHistory() async {
        let lessonIDs = lessonsForArea.compactMap(\.id)
        guard !lessonIDs.isEmpty else {
            statusCounts = nil
            return
        }

        // Compute status counts (students needing each lesson)
        // This uses the existing helper method if available, or we compute it here
        statusCounts = helper.computeLessonStatusCounts(
            for: lessonIDs,
            context: viewContext
        )
    }
}
