// RootView+NavigationGroup.swift
// The one table that decides where every destination sits: the macOS sidebar,
// the iPad sidebar, and the iPhone tab bar plus its More list all read it.
// `NavigationGroupTests` pins the shape.

import Foundation

extension RootView {
    /// Sidebar / More-list groups in display order. The raw value is the
    /// suffix of the group's old persisted expansion key.
    nonisolated enum NavigationGroupID: String, CaseIterable {
        case today, children, system
    }

    nonisolated struct NavigationGroup: Identifiable, Hashable {
        let id: NavigationGroupID
        /// The iPhone More list's section title.
        let title: String
        let items: [NavigationItem]

        /// The small heading the sidebars show above the group (sidebar style
        /// B, 2026-12-12): Daily, Classroom. The system group has none: its one
        /// row, Settings, is pinned to the bottom of the sidebar.
        var sidebarHeading: String? {
            switch id {
            case .today: "Daily"
            case .children: "Classroom"
            case .system: nil
            }
        }

        /// The groups the sidebars list from the top, under their headings.
        static var sidebarGroups: [NavigationGroup] { all.filter { $0.id != .system } }

        /// The rows pinned to the bottom of the sidebars, under the school year.
        static var pinnedItems: [NavigationItem] { all.first { $0.id == .system }?.items ?? [] }

        /// Slim sidebar (2026-12-12): three groups, six rows. Today, Up next,
        /// Work; Students (Whole class inside), Lessons; Settings. The rows
        /// that left (Attendance, Meetings, Notes, Class Grid, Calendar,
        /// Schedules, Lessons & Work) are aliases (`NavigationItem.aliases`)
        /// and open inside these, on their view (`landing`). Attendance is
        /// still a tab on iPhone and a Today button elsewhere.
        static let all: [NavigationGroup] = [
            .init(id: .today, title: "Today", items: [.today, .upNext, .work]),
            .init(id: .children, title: "Class", items: [.students, .lessons]),
            .init(id: .system, title: "System", items: [.settings])
        ]

        /// iPhone tab bar order; `RootAdaptiveTabs` adds "More" after them.
        /// Attendance is the one tab outside the groups: the iPhone's Today
        /// has no attendance button.
        static let primaryTabs: [NavigationItem] = [.today, .students, .attendance, .upNext]

        /// This group's rows as the iPhone More list shows them — the primary
        /// tabs are already in the bar, and a `Tab` may appear only once in a `TabView`.
        var secondaryItems: [NavigationItem] { items.filter { !Self.primaryTabs.contains($0) } }

        /// The groups with anything left once the primary tabs are taken out.
        static var secondaryGroups: [NavigationGroup] { all.filter { !$0.secondaryItems.isEmpty } }

        /// The group that lists the item (its canonical target for an alias).
        static func containing(_ item: NavigationItem) -> NavigationGroup? {
            all.first { $0.items.contains(item.canonical) }
        }
    }
}
