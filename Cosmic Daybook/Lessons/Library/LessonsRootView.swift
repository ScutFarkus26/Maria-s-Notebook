// Cosmic Daybook/Lessons/Library/LessonsRootView.swift
//
// The lesson library (plan "Library essentials", Step 5; mockups board 1 and
// board 7): three columns on the Mac and the iPad in landscape: Coming up
// and the albums with their strands; the chosen strand's numbered list; the
// lesson, pages first. iPad in portrait and iPhone: the list, then the lesson
// full screen.
//
// Split into multiple files:
// - LessonsRootView.swift (this file) - state and body
// - LessonsRootView+Layout.swift - the columns on each platform, toolbar
// - LessonsRootView+Selection.swift - choosing a strand and a lesson, loading
// - LessonsRootView+Requests.swift - lessons and New Lesson asked for from elsewhere
// - LessonsRootViewReordering.swift - reordering, Give, planning

import CoreData
import QuickLook
import SwiftUI

// MARK: - Supporting Types

/// Top-level grouping spine for the scope-and-sequence Map (the Overview).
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
/// came from a row's context menu (otherwise nil for a plain "New Lesson" action).
/// A lesson to open on its Original album tab at a page.
struct AlbumOpening: Equatable {
    let lessonID: UUID
    let page: AlbumPanelPage
}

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
    /// Up next stays off in the Sample Class, as on Today.
    @Environment(\.isSampleClassroom) var isSampleClassroom
    #if os(iOS)
    /// Set behind the iPhone's More tab: the library pushes into its stack.
    @Environment(\.navigationPush) var enclosingPush
    #endif

    // MARK: - Data
    /// Every lesson, in area, sort-index, order-in-sequence order: the workspace's
    /// lesson catalog, which already holds the table live, rather than a second
    /// fetch of it.
    var lessons: [CDLesson] {
        dependencies.lessonCatalog.sortedByAreaSortIndexAndOrder
    }

    // MARK: - State
    @State var model = LibraryModel()
    @State var filterState = LessonsFilterState()
    @State var expandedAreas: Set<String> = []
    /// The open lesson's place and who it is for.
    @State var standing: LibraryModel.Standing?
    /// Search results while a search is on.
    @State var searchResults: [CDLesson]?
    /// Album pages the search found ("In the albums"), and where it looks.
    @State var albumHits: [LibraryAlbumHit] = []
    @State var searchScope: LibrarySearchScope = .everywhere
    /// A lesson to open on its Original album tab at a page (Show in Album,
    /// an album search result, an album page from elsewhere).
    @State var albumOpening: AlbumOpening?
    /// An album page no lesson is linked to, shown alone in the right column.
    @State var lonePage: AlbumPanelPage?

    // MARK: - Scene Storage
    // "Lessons.selectedArea", the old map's area, and "Lessons.showingParshas"
    // are no longer read; a window that saved them opens on Up next.
    @SceneStorage("Lessons.source") var sourceRaw: String = ""
    @SceneStorage("Lessons.selectedLesson") var selectedLessonRaw: String = ""
    @SceneStorage("Lessons.searchText") var searchTextRaw: String = ""

    // MARK: - Sheet State
    @State var lessonToSchedule: CDLesson?
    /// A plan Give opened (made or already waiting), in the presentation sheet.
    @State var presentationToOpen: CDLessonAssignment?
    @State var sequenceRulesItem: SequenceRulesItem?
    @State var showingBulkEntry = false
    @State var showingOverview = false
    /// Non-nil ⇒ the Add Lesson sheet is presented. Using `.sheet(item:)` guarantees the
    /// source lesson (when present) is captured before the sheet content evaluates,
    /// which is why this isn't split into a separate `Bool` + `CDLesson?` pair.
    @State var addLessonContext: AddLessonContext?
    /// Space's Quick Look of the open lesson's pages.
    @State var previewURL: URL?

    #if os(iOS)
    @State var columnVisibility: NavigationSplitViewVisibility = .all
    /// Behind More: the source and lesson pushed.
    @State var pushedSource: LibrarySource?
    @State var pushedLessonID: UUID?
    #endif

    // MARK: - Body

    var body: some View {
        libraryLayout
        .quickLookPreview($previewURL)
        .modifier(LessonsRootSheets(root: self))
        .task { await handleInitialLoad() }
        .onChange(of: appRouter.pendingLessonID) { openPendingLesson() }
        .onChange(of: appRouter.albumPageRequest) { openAlbumPageRequest() }
        .onChange(of: appRouter.navigationDestination) { openNewLessonRequest() }
        .onChange(of: windowCreateRequests?.pending) { openNewLessonRequest() }
        // Only while on screen: a TabView keeps this tab alive behind the others.
        .onPresentationDataChangeWhenVisible(of: Self.watchedEntities, in: viewContext, catchUpOnAppear: true) {
            reloadAll()
        }
        // A strand moved on another device: the sidebar reads the new order.
        .onReceiveWhenVisible(FilterOrderStore.remoteSequenceOrderChanges(), catchUpOnAppear: false) {
            FilterOrderStore.resetCache()
            reloadAll()
        }
        .onChange(of: filterState.debouncedSearchText) { _, text in runSearch(text) }
        .onChange(of: searchScope) { runSearch(filterState.debouncedSearchText) }
        // The album pages, found off the main actor; a new query cancels the last.
        .task(id: albumSearchKey) { await runAlbumSearch() }
        .onChange(of: filterState.searchText) { _, text in searchTextRaw = text }
    }

    /// What the library reads: a change to any of them reloads it.
    static let watchedEntities: Set<String> = [
        "Lesson", "LessonAttachment", "LessonAssignment", "LessonPresentation", "Strand", "Student"
    ]
}

/// The screen's sheets, kept off its body so it type-checks quickly.
private struct LessonsRootSheets: ViewModifier {
    let root: LessonsRootView

    func body(content: Content) -> some View {
        content
            .sheet(item: binding(\.lessonToSchedule)) { lesson in root.lessonScheduleSheet(lesson) }
            .sheet(item: binding(\.presentationToOpen)) { plan in
                PresentationDetailView(lessonAssignment: plan) { root.presentationToOpen = nil }
                    .studentDetailSheetSizing()
            }
            .sheet(item: binding(\.sequenceRulesItem)) { item in
                SequenceRulesSheet(area: item.area, sequence: item.sequence)
            }
            .sheet(item: binding(\.addLessonContext)) { context in
                AddLessonView(
                    defaultArea: context.startingArea(orElse: root.model.source?.area),
                    defaultSequence: context.startingSequence,
                    defaultSection: context.source?.section,
                    onLessonCreated: { newLesson in
                        if let source = context.source {
                            root.insertLessonAfter(newLesson: newLesson, after: source)
                        }
                    }
                )
            }
            .sheet(isPresented: Binding(get: { root.showingBulkEntry }, set: { root.showingBulkEntry = $0 })) {
                BulkLessonsEntryView(defaultArea: root.model.source?.area)
            }
            .sheet(isPresented: Binding(get: { root.showingOverview }, set: { root.showingOverview = $0 })) {
                root.overviewSheet
            }
    }

    private func binding<Value>(_ path: ReferenceWritableKeyPath<LessonsRootView, Value?>) -> Binding<Value?> {
        Binding(get: { root[keyPath: path] }, set: { root[keyPath: path] = $0 })
    }
}
