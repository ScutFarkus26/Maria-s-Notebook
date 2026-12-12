// RootAdaptiveTabs.swift
// iOS-only adaptive tabs (iPhone and iPad mini bottom tab bar / iPad sidebar) - extracted from RootDetailContent.

#if os(iOS)
import SwiftUI

/// Adaptive tabs that show a tab bar on iPhone and a sidebar on iPad.
/// Uses `.sidebarAdaptable` so iPad users can toggle between tab bar and sidebar.
/// The iPad mini gets the iPhone's floating glass bar at the bottom instead: the
/// tab view alone sees a compact size class, and each tab's content gets the
/// real one back so its layout stays the iPad's.
///
/// The bar's four tabs and the grouped sections behind "More" both come from
/// `RootView.NavigationGroup`, the same table the macOS sidebar reads. Where
/// the bar is at the bottom, "More" is the app's own tab (`RootMoreTab`).
struct RootAdaptiveTabs: View {
    @Binding var selectedNavItem: RootView.NavigationItem
    /// The class menu at the foot of the full-size iPad's sidebar.
    let workspaceStore: ClassroomWorkspaceStore
    let switchClassroom: (ClassroomWorkspace) -> Void
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// The More tab's stack, and the destination at its bottom.
    @State private var morePath = NavigationPath()
    @State private var moreOpenItem: RootView.NavigationItem?
    @Environment(\.appRouter) private var appRouter

    var body: some View {
        Group {
            if Self.usesMoreList {
                TabView(selection: tabBarSelection) {
                    primaryTabs
                    Tab(RootView.NavigationItem.more.displayName, systemImage: "ellipsis",
                        value: RootView.NavigationItem.more) {
                        RootMoreTab(
                            selectedNavItem: $selectedNavItem,
                            openItem: $moreOpenItem,
                            path: $morePath,
                            pageSizeClass: horizontalSizeClass
                        )
                    }
                }
            } else {
                TabView(selection: sidebarSelection) {
                    sidebarTabs
                }
                // Sidebar style B: the class and school year at the sidebar's
                // foot. The corner controls keep them too, for when the
                // sidebar is hidden.
                .tabViewSidebarBottomBar {
                    VStack(alignment: .leading, spacing: 8) {
                        ClassroomWorkspacePicker(
                            workspaceStore: workspaceStore,
                            choose: switchClassroom,
                            inSidebar: true
                        )
                        SchoolYearPicker(style: .sidebar)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        // A full-size iPad has no Attendance row: Today opens its sheet.
        .onChange(of: selectedNavItem, initial: true) { _, item in
            guard item == .attendance, !Self.usesMoreList else { return }
            appRouter.screenLanding = .attendanceSheet
            selectedNavItem = .today
        }
        .environment(\.horizontalSizeClass, Self.usesBottomTabBar ? .compact : horizontalSizeClass)
    }

    /// The bar's selection: a destination behind More selects More, and More
    /// selected again shows what was open there.
    private var tabBarSelection: Binding<RootView.NavigationItem> {
        Binding(
            get: {
                RootView.NavigationGroup.primaryTabs.contains(selectedNavItem) ? selectedNavItem : .more
            },
            set: { tab in
                selectedNavItem = tab == .more ? (moreOpenItem ?? .more) : tab
            }
        )
    }

    /// The full-size iPad's selection. With the iOS 27 SDK a `TabView` may crash
    /// when its selection names no tab, so a page that isn't one here (More, or a
    /// retired item restored from an old build) shows its canonical page, or Today.
    private var sidebarSelection: Binding<RootView.NavigationItem> {
        Binding(
            get: { Self.visibleSidebarTab(for: selectedNavItem) },
            set: { selectedNavItem = $0 }
        )
    }

    /// The tab a full-size iPad shows for `item`: the item, its canonical page,
    /// or Today (Attendance, a Today toolbar button there, lands on Today).
    static func visibleSidebarTab(for item: RootView.NavigationItem) -> RootView.NavigationItem {
        let visible = Set(RootView.NavigationGroup.all.flatMap(\.items))
        if visible.contains(item) { return item }
        if visible.contains(item.canonical) { return item.canonical }
        return .today
    }

    /// True on the iPad mini, the only iPad whose screen is 744 points on its
    /// short side (the next size up is 820). Reads the screen, not the window,
    /// so resizing a window never moves the bar.
    static var usesBottomTabBar: Bool {
        guard UIDevice.current.userInterfaceIdiom == .pad,
              let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return false }
        let bounds = scene.screen.bounds
        return min(bounds.width, bounds.height) <= 744
    }

    /// A tab's page, with the size class the tab view's override hid.
    private func page(_ item: RootView.NavigationItem) -> some View {
        RootDetailContent(selectedNavItem: item)
            .environment(\.horizontalSizeClass, horizontalSizeClass)
    }

    /// True where the secondary tabs live behind "More" rather than in a sidebar.
    private static var usesMoreList: Bool {
        UIDevice.current.userInterfaceIdiom == .phone || usesBottomTabBar
    }

    /// Pages whose root view already holds its own `NavigationStack` (or, for
    /// Students and Lessons, a split view that collapses to one); a second one
    /// around them would nest stacks. Behind More they leave theirs out and
    /// push into `RootMoreTab`'s instead.
    static let pagesWithOwnStack: Set<RootView.NavigationItem> = [
        .today, .students, .attendance, .lessons,
        .settings
    ]

    /// A tab's page on a phone-sized layout. The tab bar gives a page no
    /// navigation stack, so its title never showed and a row inside it had
    /// nowhere to push; each page without one gets its own.
    @ViewBuilder
    private func phonePage(_ item: RootView.NavigationItem) -> some View {
        if (Self.usesMoreList || horizontalSizeClass == .compact)
            && !Self.pagesWithOwnStack.contains(item.canonical) {
            NavigationStack {
                page(item)
            }
        } else {
            page(item)
        }
    }

    /// Top-level tabs (visible in the tab bar on iPhone).
    @TabContentBuilder<RootView.NavigationItem>
    private var primaryTabs: some TabContent<RootView.NavigationItem> {
        ForEach(RootView.NavigationGroup.primaryTabs) { item in
            Tab(item.displayName, systemImage: item.icon, value: item) {
                phonePage(item)
            }
        }
    }

    /// The full-size iPad's sidebar: the groups in order under the Mac's
    /// headings, Daily and Class (sidebar style B, 2026-12-12), then Settings
    /// last. Every row once; Settings stays a tab, since a selection that
    /// names no tab can crash the `TabView`.
    @TabContentBuilder<RootView.NavigationItem>
    private var sidebarTabs: some TabContent<RootView.NavigationItem> {
        ForEach(RootView.NavigationGroup.sidebarGroups) { group in
            TabSection(group.sidebarHeading ?? group.title) {
                ForEach(group.items) { item in
                    Tab(item.displayName, systemImage: item.icon, value: item) {
                        phonePage(item)
                    }
                }
            }
        }
        ForEach(RootView.NavigationGroup.pinnedItems) { item in
            Tab(item.displayName, systemImage: item.icon, value: item) {
                phonePage(item)
            }
        }
    }
}

#endif
