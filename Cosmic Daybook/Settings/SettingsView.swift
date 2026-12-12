import SwiftUI
import CoreData

// MARK: - SettingsView

struct SettingsView: View {
    private let showsPageHeader: Bool
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dependencies) private var dependencies
    @Environment(\.appRouter) private var appRouter
    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    /// A card the status rows opened (wide layout); cleared once another category is picked.
    @State var requestedFocus: SettingsCopy.Group?
    @State private var searchText = ""
    /// The iPhone's pushed panes, so the status rows can open a category.
    /// Unused in the More tab, whose stack the panes push into instead.
    @State var compactPath: [SettingsPaneRoute] = []
    /// The More tab's stack on iPhone; nil where Settings roots its own (the
    /// Mac's Settings window, the iPad sidebar).
    @Environment(\.navigationPush) var enclosingPush
    @AppStorage(UserDefaultsKeys.settingsSelectedCategory) var selectedCategoryRaw: String = ""
    #if os(macOS)
    /// The sidebar width the guide last dragged it to.
    @AppStorage(UserDefaultsKeys.settingsSidebarWidth) private var storedSidebarWidth: Double = 240
    /// The width while the sidebar's edge is being dragged; saved when let go.
    @State private var draggedSidebarWidth: CGFloat?
    private static let sidebarWidthRange: ClosedRange<CGFloat> = 200...420
    #endif

    init(showsPageHeader: Bool = true) {
        self.showsPageHeader = showsPageHeader
    }

    var isCompact: Bool {
        #if os(iOS)
        return horizontalSizeClass == .compact
        #else
        return false
        #endif
    }

    /// The open category; a selection saved by an older build maps onto the new categories.
    var selectedCategory: SettingsCategory {
        SettingsCategory(storedValue: selectedCategoryRaw) ?? .landing
    }

    var selectedCategoryBinding: Binding<SettingsCategory?> {
        Binding<SettingsCategory?>(
            get: { selectedCategory },
            set: { selectedCategoryRaw = ($0 ?? .landing).rawValue }
        )
    }

    var filteredCategories: [SettingsCategory] {
        SettingsCategory.visibleCategories.filter { $0.matches(searchText) }
    }

    private func categories(in section: SettingsCategory.Section) -> [SettingsCategory] {
        filteredCategories.filter { $0.section == section }
    }

    private var isSearching: Bool { SettingsSearch.isSearching(searchText) }

    /// A search that matches nothing at all.
    private var hasNoResults: Bool { isSearching && filteredCategories.isEmpty }

    /// The card the wide layout scrolls to and outlines: the open category's
    /// first card that matches the search.
    private var searchFocus: SettingsCopy.Group? {
        SettingsSearch.firstMatchingGroup(in: selectedCategory, query: searchText)
    }

    /// The wide layout's card to show: a search match, else a card a status row asked for.
    private var paneFocus: SettingsCopy.Group? {
        searchFocus ?? requestedFocus.flatMap { $0.category == selectedCategory ? $0 : nil }
    }

    private var trimmedSearchText: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var sidebarWidth: CGFloat {
        #if os(macOS)
        let range = Self.sidebarWidthRange
        return draggedSidebarWidth ?? min(max(CGFloat(storedSidebarWidth), range.lowerBound), range.upperBound)
        #else
        return horizontalSizeClass == .regular ? 260 : 200
        #endif
    }

    var body: some View {
        Group {
            if enclosingPush != nil {
                // Pushed into the More tab's stack: its bar has the one back
                // button and shows the title; a stack here added a second of each.
                settingsPage
            } else {
                NavigationStack(path: $compactPath) {
                    settingsPage
                }
                .inlineNavigationTitle()
            }
        }
        .onChange(of: selectedCategoryRaw) { _, _ in
            // A card a status row asked for belongs to that one visit.
            if requestedFocus?.category != selectedCategory { requestedFocus = nil }
        }
        .onChange(of: isCompact) { _, compact in
            // The pushed panes belong to the iPhone list; the wide layout has none.
            if !compact { compactPath.removeAll() }
        }
        // Calendar and Schedules left the sidebar for here (2026-12-12): a
        // jump to either opens its category.
        .onChange(of: appRouter.screenLanding, initial: true) { _, _ in
            if let category = appRouter.consumeScreenLanding(where: { landing -> SettingsCategory? in
                if case .settings(let target) = landing { return SettingsCategory(rawValue: target.rawValue) }
                return nil
            }) {
                openCategory(category)
            }
        }
        .onAppear {
            if !UserDefaults.standard.bool(forKey: UserDefaultsKeys.ephemeralSessionFlag) {
                UserDefaults.standard.removeObject(forKey: UserDefaultsKeys.lastStoreErrorDescription)
            }
        }
    }

    private var settingsPage: some View {
        VStack(spacing: 0) {
            if showsPageHeader {
                ViewHeader(title: "Settings")
                Divider()
            }
            settingsContent
        }
    }

    // MARK: - Layout Switching

    @ViewBuilder
    private var settingsContent: some View {
        if isCompact {
            compactSettingsList
        } else {
            wideSettingsLayout
        }
    }

    // MARK: - Wide Layout (Mac / iPad)

    private var wideSettingsLayout: some View {
        HStack(spacing: 0) {
            settingsSidebar
                .frame(width: sidebarWidth)
            #if os(macOS)
            SettingsSidebarResizeHandle(
                width: sidebarWidth,
                range: Self.sidebarWidthRange,
                onChange: { draggedSidebarWidth = $0 },
                onEnd: { width in
                    storedSidebarWidth = Double(width)
                    draggedSidebarWidth = nil
                }
            )
            #else
            Divider()
            #endif
            settingsDetailPane
        }
        #if os(macOS)
        // The window's title follows the open pane (HIG Settings).
        .navigationTitle(selectedCategory.displayName)
        #endif
    }

    private var settingsSidebar: some View {
        VStack(spacing: 0) {
            SettingsSidebarSearchField(text: $searchText)
                .padding(.horizontal, AppTheme.Spacing.compact)
                .padding(.top, AppTheme.Spacing.compact)
                .padding(.bottom, AppTheme.Spacing.small)

            List(selection: selectedCategoryBinding) {
                statusSection
                ForEach(SettingsCategory.Section.allCases, id: \.self) { section in
                    let sectionCategories = categories(in: section)
                    if !sectionCategories.isEmpty {
                        Section(section.title) {
                            ForEach(sectionCategories) { category in
                                categoryRow(category)
                                    .tag(category)
                            }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .overlay(alignment: .top) {
                if hasNoResults {
                    Text("No settings match “\(trimmedSearchText)”")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, AppTheme.Spacing.compact)
                        .padding(.top, AppTheme.Spacing.large)
                }
            }
        }
        .background(SettingsStyle.groupBackgroundColor.opacity(UIConstants.OpacityConstants.half))
        .onChange(of: searchText) { _, _ in
            let filtered = filteredCategories
            if filtered.count == 1, let match = filtered.first {
                selectedCategoryRaw = match.rawValue
            }
        }
    }

    // MARK: - Connection Status Dots

    @ViewBuilder
    private func connectionStatusDot(for category: SettingsCategory) -> some View {
        switch category {
        case .syncBackup:
            SyncSkyIcon(health: dependencies.cloudKitSyncStatusService.syncHealth)
                .font(.caption)
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var settingsDetailPane: some View {
        if hasNoResults {
            ContentUnavailableView.search(text: trimmedSearchText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if selectedCategory == .syncBackup {
            syncBackupWidePage(focus: paneFocus)
                .id(selectedCategoryRaw)
        } else if selectedCategory.isFullPage {
            settingsPaneContent(for: selectedCategory)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(selectedCategoryRaw)
        } else {
            // While searching, scrolls to the open category's first matching card.
            SettingsPaneScrollView(focus: paneFocus?.anchorID) {
                VStack(alignment: .leading, spacing: SettingsStyle.groupSpacing) {
                    SettingsCategoryHeader(category: selectedCategory)
                    settingsPaneContent(for: selectedCategory)
                }
                .frame(maxWidth: 700)
                .padding(.horizontal, AppTheme.Spacing.large)
                .padding(.vertical, AppTheme.Spacing.medium)
                .frame(maxWidth: .infinity)
                .transition(.opacity)
                .id(selectedCategoryRaw)
            }
            .animation(.easeInOut(duration: 0.2), value: selectedCategoryRaw)
        }
    }

    // MARK: - Compact Layout (iPhone)

    private var compactSettingsList: some View {
        List {
            statusSection
            ForEach(SettingsCategory.Section.allCases, id: \.self) { section in
                let sectionCategories = categories(in: section)
                if !sectionCategories.isEmpty {
                    Section(section.title) {
                        ForEach(sectionCategories) { category in
                            NavigationLink(value: SettingsPaneRoute(category: category)) {
                                categoryRow(category)
                            }
                            // While searching, the matching cards, each opening its pane at that card.
                            ForEach(SettingsSearch.matchingGroups(in: category, query: searchText)) { group in
                                NavigationLink(value: SettingsPaneRoute(category: category, focus: group)) {
                                    SettingsSearchResultRow(group: group)
                                }
                            }
                        }
                    }
                }
            }
        }
        .overlay {
            if hasNoResults {
                ContentUnavailableView.search(text: trimmedSearchText)
            }
        }
        .searchable(text: $searchText, prompt: "Search settings")
        .navigationDestination(for: SettingsPaneRoute.self) { route in
            Group {
                if route.category == .syncBackup {
                    // Its own grouped form, which scrolls itself.
                    SyncBackupPane(focus: route.focus, opensAdvancedForFocus: true)
                } else if route.category.isFullPage {
                    settingsPaneContent(for: route.category)
                } else {
                    SettingsPaneScrollView(focus: route.focus?.anchorID) {
                        settingsPaneContent(for: route.category)
                            .padding(.horizontal, AppTheme.Spacing.medium)
                            .padding(.vertical, AppTheme.Spacing.compact)
                    }
                }
            }
            .navigationTitle(route.category.displayName)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.large)
            #endif
        }
    }

    // MARK: - Rows

    /// What's New, the status row and what needs the guide, above the
    /// categories; hidden while searching.
    @ViewBuilder
    private var statusSection: some View {
        if !isSearching {
            SettingsDashboardView(onOpen: openCategory, onOpenCard: openCard)
        }
    }

    private func categoryRow(_ category: SettingsCategory) -> some View {
        HStack(spacing: 10) {
            SettingsCategoryIcon(category: category)
            VStack(alignment: .leading, spacing: AppTheme.Spacing.xxsmall) {
                Text(category.displayName)
                Text(category.subtitle)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            Spacer()
            connectionStatusDot(for: category)
        }
    }
}

// The `#Preview` closure is expanded and type-checked in every compiler job
// for the module; a private view is checked once, in this file's job.
private struct SettingsViewPreview: View {
    var body: some View {
        SettingsView()
    }
}

#Preview {
    SettingsViewPreview()
}
