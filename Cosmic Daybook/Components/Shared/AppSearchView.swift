import SwiftUI

/// App-wide search view with results grouped by entity type.
struct AppSearchView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    @State private var results: [SearchResult] = []
    @FocusState private var isSearchFieldFocused: Bool

    private let searchIndex = SearchIndexService.shared

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchBar
                Divider()
                if !searchIndex.isReady {
                    // Active work in progress — show a real spinner, not an empty state.
                    VStack(spacing: 12) {
                        ProgressView()
                            .controlSize(.large)
                        Text("Getting search ready…")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityElement(children: .combine)
                } else if searchText.isEmpty {
                    ContentUnavailableView("Search everything", systemImage: "magnifyingglass",
                        description: Text("Notes, lessons, students, to-dos, and work items"))
                } else if results.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else {
                    resultsList
                }
            }
            .navigationTitle("Search")
            .inlineNavigationTitle()
            // The index can be purged under memory pressure; rebuild it here so
            // opening search always ends in a usable index rather than a
            // permanent "Getting search ready…" spinner.
            .task { await searchIndex.ensureReady() }
            // Anything typed while the index was getting ready was searched
            // against nothing; run it again now there is something to search.
            .onChange(of: searchIndex.isReady) { _, isReady in
                if isReady { performSearch(query: searchText) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 400)
        #else
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        #endif
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search…", text: $searchText)
                .textFieldStyle(.plain)
                .focused($isSearchFieldFocused)
                // The sheet exists to type into; opening it and then having to
                // tap the field was one tap too many.
                .onAppear { isSearchFieldFocused = true }
                .onChange(of: searchText) { _, query in
                    performSearch(query: query)
                }
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                    results = []
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                    .accessibilityLabel("Clear search")
                    .help("Clear search")
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var resultsList: some View {
        let grouped = Dictionary(grouping: results) { $0.entityType }
        let orderedTypes: [SearchableEntityType] = [.student, .lesson, .note, .work, .todo]

        return List {
            ForEach(orderedTypes, id: \.self) { type in
                if let items = grouped[type], !items.isEmpty {
                    Section(type.sectionTitle) {
                        ForEach(items) { result in
                            HStack(spacing: 10) {
                                Image(systemName: type.iconName)
                                    .foregroundStyle(type.iconColor)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(result.title)
                                        .font(.body)
                                        .lineLimit(1)
                                    if !result.snippet.isEmpty {
                                        Text(result.snippet)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
    }

    private func performSearch(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2 else {
            results = []
            return
        }
        results = searchIndex.search(query: trimmed, limit: 50)
    }
}

// MARK: - Entity Type Display

extension SearchableEntityType {
    var sectionTitle: String {
        switch self {
        case .student: return "Students"
        case .lesson: return "Lessons"
        case .note: return "Notes"
        case .todo: return "To-dos"
        case .work: return "Work"
        }
    }

    var iconName: String {
        switch self {
        case .student: return "person.fill"
        case .lesson: return "book.fill"
        case .note: return "note.text"
        case .todo: return "checklist"
        case .work: return "hammer.fill"
        }
    }

    var iconColor: Color {
        switch self {
        case .student: return .blue
        case .lesson: return .purple
        case .note: return .orange
        case .todo: return .green
        case .work: return .indigo
        }
    }
}
