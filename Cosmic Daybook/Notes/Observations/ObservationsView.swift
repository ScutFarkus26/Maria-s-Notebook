import SwiftUI
import CoreData

// UnifiedObservationItem moved to Observations/UnifiedObservationItem.swift
// Data loading delegated to ObservationsDataLoader
// Filtering delegated to ObservationsFilterService

struct ObservationsView: View {
    @Environment(\.managedObjectContext) var viewContext
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif

    // Composer
    @State private var isShowingComposer = false

    // Loaded items (unfiltered) - now includes all note types
    @State var loadedItems: [UnifiedObservationItem] = []
    /// Every tag on `loadedItems`, sorted by display name for the tag menu.
    /// Set wherever `loadedItems` is, instead of rebuilt on every render.
    @State var usedTags: [String] = []
    @State var isLoading: Bool = false

    // Filters (applied in-memory) - uses ObservationsFilterService.ScopeFilter
    @State var selectedFilterTags: Set<String> = []
    @State var selectedScope: ObservationsFilterService.ScopeFilter = .all
    @State var searchText: String = ""

    @State var noteBeingEdited: CDNote?

    // Lookup cache for student names shown on rows
    @State var studentsByID: [UUID: CDStudent] = [:]

    var body: some View {
        mainContentView
            .searchable(text: $searchText)
            .onAppear { loadFirstPageIfNeeded() }
            .onChange(of: loadedItems.map(\.id)) { _, _ in
                loadStudentsIfNeeded(for: filteredItems)
            }
            .onChange(of: selectedFilterTags) { _, _ in
                // Tags are filtered in-memory; keep pages as-is
                loadStudentsIfNeeded(for: filteredItems)
            }
            .onChange(of: selectedScope) { _, _ in
                loadStudentsIfNeeded(for: filteredItems)
            }
            .onChange(of: searchText) { _, _ in
                loadStudentsIfNeeded(for: filteredItems)
            }
            .sheet(isPresented: $isShowingComposer) {
                QuickNoteSheet()
            }
            #if os(iOS)
            .sheet(item: $noteBeingEdited) { note in
                NoteEditSheet(note: note) {
                    noteBeingEdited = nil
                    reloadAllNotes()
                }
            }
            #else
            .onChange(of: noteBeingEdited?.id) { _, _ in
                guard let noteID = noteBeingEdited?.id else { return }
                openWindow(id: "NoteEditorWindow", value: noteID)
                noteBeingEdited = nil
            }
            #endif
            // Only while on screen: a TabView keeps this tab alive behind the
            // others. `.onAppear` above loads only an empty list, so a save
            // missed while hidden is caught up once on return (this appear
            // hook runs after that one, being further out).
            .onReceiveWhenVisible(NotificationCenter.default.publisher(for: .noteDidSave)) {
                reloadAllNotes()
            }
    }

    private var mainContentView: some View {
        NavigationStack {
            VStack(spacing: 8) {
                // Filters
                filterBar

                // List
                observationsList
            }
            .navigationTitle("Observations")
            .toolbar {
                toolbarContent
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                isShowingComposer = true
            } label: {
                Label("New Note", systemImage: "square.and.pencil")
            }
        }
    }
}
