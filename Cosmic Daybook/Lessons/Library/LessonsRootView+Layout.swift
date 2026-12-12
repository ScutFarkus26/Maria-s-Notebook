// LessonsRootView+Layout.swift
// The library's columns on each platform.
//
// - Mac: three panes in an HSplitView, not a NavigationSplitView: nested in
//   the window's split view, macOS hands an inner split view's columns a
//   leading inset that counts the window's sidebar twice (Students does the
//   same).
// - iPad: a three-column NavigationSplitView. In portrait the lesson fills
//   the screen once chosen, the list sliding over it from the sidebar
//   button; in a compact window the columns collapse to a stack.
// - iPhone, behind More: the list pushes the strand, the strand the lesson.

import CoreData
import SwiftUI

extension LessonsRootView {

    // MARK: - Bindings

    var sourceSelection: Binding<LibrarySource?> {
        Binding(get: { model.source }, set: { source in
            guard let source else { return }
            select(source)
            #if os(iOS)
            if enclosingPush != nil { pushedSource = source }
            #endif
        })
    }

    var lessonSelection: Binding<UUID?> {
        Binding(get: { model.selectedLessonID }, set: { id in
            selectLesson(id)
            #if os(iOS)
            if enclosingPush != nil { pushedLessonID = id }
            #endif
        })
    }

    var chipSelection: Binding<LibraryChip?> {
        Binding(get: { model.chip }, set: { model.chip = $0 })
    }

    // MARK: - Columns

    var sidebarColumn: some View {
        LibrarySidebarView(model: model, selection: sourceSelection, expanded: $expandedAreas)
    }

    @ViewBuilder
    var listColumn: some View {
        if case .openStrands = model.source, searchResults == nil, let board = model.interest {
            StrandInterestView(
                board: board, students: model.rosterStudents,
                onPlan: { planGroup($0) }, onAdd: { addAsk(to: $0, children: $1) },
                onOpenLesson: { id in lessonSelection.wrappedValue = UUID(uuidString: id) }
            )
        } else {
            strandListColumn
        }
    }

    private var strandListColumn: some View {
        LibraryListColumn(
            model: model,
            selection: lessonSelection,
            chip: chipSelection,
            searchResults: searchResults,
            albumHits: albumHits,
            searchScope: $searchScope,
            onOpenAlbumHit: { openAlbumHit($0) },
            onPreview: previewSelectedPages,
            onMove: moveLesson(_:onto:),
            rowMenu: { AnyView(rowMenu(for: $0)) }
        )
    }

    @ViewBuilder
    var lessonColumn: some View {
        if let lesson = selectedLesson {
            LessonDetailView(
                lesson: lesson,
                allLessons: lessons,
                standing: standing?.lessonID == lesson.id ? standing : nil,
                onDone: { selectLesson(nil) },
                onOpen: { open($0) },
                onGive: { give($0) },
                albumStart: albumOpening?.lessonID == lesson.id ? albumOpening?.page : nil
            )
            // A fresh page per lesson: the form's draft and file state belong to one lesson.
            .id(lesson.objectID)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.Colors.paneBackground)
        } else if let lonePage {
            // An album page no lesson in the library is linked to.
            AlbumPageReader(start: lonePage, note: "Not a lesson in your library") {
                Text(AlbumLibrary.shared.album(id: lonePage.albumID)?.title
                     ?? Album.cleanTitle(from: URL(fileURLWithPath: lonePage.albumID)))
                    .font(AppTheme.ScaledFont.bodySemibold)
                    .lineLimit(1)
            }
            .id(lonePage.id)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.Colors.paneBackground)
        } else {
            ContentUnavailableView(
                "No Lesson Open", systemImage: "book.closed",
                description: Text("Choose a lesson in the list to see its pages.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Platforms

    @ViewBuilder
    var libraryLayout: some View {
        #if os(macOS)
        HSplitView {
            sidebarColumn
                .frame(minWidth: 200, idealWidth: 240, maxWidth: 320)
            listColumn
                .frame(minWidth: 300, idealWidth: 390, maxWidth: 560)
            lessonColumn
                .frame(minWidth: 420, maxWidth: .infinity)
        }
        .navigationTitle("Lessons")
        .navigationSubtitle(navigationSubtitle)
        .searchable(text: $filterState.searchText, placement: .toolbar, prompt: "Search lessons and albums")
        .toolbar { libraryToolbar }
        #else
        if enclosingPush != nil {
            pushedLayout
        } else {
            splitLayout
        }
        #endif
    }

    #if os(macOS)
    private var navigationSubtitle: String {
        if case .openStrands(let area) = model.source { return "\(area) › Open strands" }
        return model.content.map { "\($0.source.area ?? "") › \($0.title)" } ?? ""
    }
    #endif

    #if os(iOS)
    private var splitLayout: some View {
        GeometryReader { proxy in
            let isPortrait = proxy.size.width < proxy.size.height
            // One style either way, so turning the iPad keeps the split view
            // (and an edit in progress); in portrait the lesson takes the
            // screen once chosen, the list sliding over it.
            splitView
                .navigationSplitViewStyle(.balanced)
                .onChange(of: model.selectedLessonID) { _, id in
                    if isPortrait, id != nil { columnVisibility = .detailOnly }
                }
        }
    }

    private var splitView: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebarColumn
                .navigationTitle("Lessons")
                .toolbar { libraryToolbar }
        } content: {
            listColumn
                .navigationTitle(listTitle)
                .navigationBarTitleDisplayMode(.inline)
                .searchable(text: $filterState.searchText, prompt: "Search lessons and albums")
        } detail: {
            lessonColumn
        }
    }

    /// Behind More: the albums (or, while searching, the results), pushing
    /// the strand, then the lesson. Coming back clears the choice, so the
    /// same row pushes again.
    private var pushedLayout: some View {
        Group {
            if searchResults != nil { listColumn } else { sidebarColumn }
        }
        .navigationTitle("Lessons")
        .toolbar { libraryToolbar }
        .searchable(text: $filterState.searchText, prompt: "Search lessons and albums")
        .navigationDestination(item: $pushedSource) { _ in
            listColumn
                .navigationTitle(listTitle)
                .navigationDestination(item: $pushedLessonID) { _ in
                    lessonColumn
                }
        }
        .navigationDestination(item: searchPushedLessonID) { _ in
            lessonColumn
        }
        .onChange(of: pushedSource) { _, source in
            if source == nil { model.source = nil }
        }
        .onChange(of: pushedLessonID) { _, id in
            if id == nil { selectLesson(nil) }
        }
    }

    private var listTitle: String {
        if case .openStrands = model.source { return "Open strands" }
        return model.content?.title ?? ""
    }

    /// A lesson chosen from search results, which push it straight from the root.
    private var searchPushedLessonID: Binding<UUID?> {
        Binding(get: { pushedSource == nil ? pushedLessonID : nil }, set: { pushedLessonID = $0 })
    }

    #endif

    // MARK: - Toolbar

    @ToolbarContentBuilder
    var libraryToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Overview", systemImage: "rectangle.grid.1x2") { showingOverview = true }
                .help("Every album's strands at a glance")
            Menu("New", systemImage: "plus") {
                Button("New Lesson", systemImage: "plus.circle") {
                    addLessonContext = AddLessonContext(source: nil)
                }
                Button("Bulk Entry…", systemImage: "square.grid.3x3") { showingBulkEntry = true }
            }
            .help("Add lessons")
        }
    }

    // MARK: - Row menu

    @ViewBuilder
    func rowMenu(for lesson: CDLesson) -> some View {
        #if os(macOS)
        Button("Open in New Window", systemImage: "uiwindow.split.2x1") {
            if let id = lesson.id { openLessonInNewWindow(id) }
        }
        #endif
        ShowInAlbumButton(lesson: lesson)
        if case .strand = model.source, searchResults == nil, !lesson.isTeacherNote {
            Divider()
            Button("New Lesson After", systemImage: "plus") { addLessonContext = AddLessonContext(source: lesson) }
            Button("Move Up", systemImage: "arrow.up") { stepLesson(lesson, by: -1) }
            Button("Move Down", systemImage: "arrow.down") { stepLesson(lesson, by: 1) }
        }
    }

    // MARK: - Overview

    var overviewSheet: some View {
        LibraryOverviewSheet(
            lessons: lessons.filter { !$0.isRetired },
            onSelectStrand: { key in
                let name = LessonRepository.isUngroupedLabel(key.sequence) ? "" : key.sequence
                select(.strand(area: key.area, name: name))
            },
            onMoveStrands: { area, order in applySequenceOrder(order, in: area) },
            onStrandRules: { key in sequenceRulesItem = SequenceRulesItem(area: key.area, sequence: key.sequence) }
        )
    }
}
