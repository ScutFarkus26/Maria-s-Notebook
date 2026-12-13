// RootSidebar.swift
// Sidebar navigation for RootView - extracted for maintainability
//
// Both bodies read `RootView.NavigationGroup.all`; the iPhone / iPad tabs in
// RootAdaptiveTabs read the same table.

import SwiftUI
import CoreData

/// Sidebar with grouped sections (Source List style) for selecting navigation items.
struct RootSidebar: View {
    @Binding var selection: RootView.NavigationItem
    /// The class menu at the foot of the sidebar, and how it switches
    /// (`RootView.requestClassroomSwitch`, which asks first when needed).
    let workspaceStore: ClassroomWorkspaceStore
    let switchClassroom: (ClassroomWorkspace) -> Void
    /// This window's own create actions: the shared router flags opened an
    /// editor in every main window at once, or in the one behind the key one.
    @Environment(\.quickCaptureActions) private var quickCapture

    var body: some View {
        #if os(macOS)
        macOSSidebar
        #else
        visionOSSidebar
        #endif
    }
}

// MARK: - Platform Sidebars

extension RootSidebar {
    #if os(macOS)
    /// Sidebar style A (2026-12-13): Today, Up next, Work; a thin line;
    /// Students, Lessons; Coming up below them, with no box; then the class
    /// and school year on one line, a thin line, and Settings at the bottom.
    /// No headings. The rows stay the list's own selection, so ↑/↓ and
    /// VoiceOver work as in any sidebar; the list's highlight is tinted the
    /// selected row's fill, which the row draws too.
    var macOSSidebar: some View {
        List(selection: $selection) {
            ForEach(Array(RootView.NavigationGroup.sidebarGroups.enumerated()), id: \.element.id) { index, group in
                if index > 0 {
                    // No tag: the arrow keys and the selection pass it by.
                    SidebarRule()
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                ForEach(group.items) { item in
                    sidebarRow(item)
                }
            }
            // Coming up, set apart from the rows: no tag, so the arrow keys
            // and the selection pass it by.
            SidebarComingUpPanel { selection = .settings }
                // 14 pt, then the line's 17 pt slot: the heading sits about 30 pt
                // below Lessons.
                .listRowInsets(EdgeInsets(top: 14, leading: 0, bottom: 4, trailing: 0))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        .listStyle(.sidebar)
        // The list's highlight in the selected row's own fill.
        .tint(Garden.sidebarSelection)
        // The Garden look's sidebar paper.
        .scrollContentBackground(.hidden)
        .background(Garden.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // The class and school year on one line, then 14 pt, a thin
            // line and 10 pt above Settings.
            VStack(alignment: .leading, spacing: 0) {
                SidebarClassAndYear(workspaceStore: workspaceStore, switchClassroom: switchClassroom)
                    .padding(.leading, 10)
                Divider()
                    .padding(.top, 14)
                    .padding(.bottom, 10)
                ForEach(RootView.NavigationGroup.pinnedItems) { item in
                    pinnedRow(item)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 4)
            .padding(.bottom, 12)
            .background(Garden.sidebar)
        }
    }

    /// A row pinned below the list (Settings): a button drawn like the rows.
    private func pinnedRow(_ item: RootView.NavigationItem) -> some View {
        Button { selection = item } label: {
            SidebarRowLabel(item: item, isSelected: selection.canonical == item)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selection.canonical == item ? .isSelected : [])
        .accessibilityHint(item.accessibilityHint)
    }

    @ViewBuilder
    private func sidebarRow(_ item: RootView.NavigationItem) -> some View {
        let row = SidebarRowLabel(item: item, isSelected: selection.canonical == item)
            .tag(item)
            .accessibilityHint(item.accessibilityHint)
            // 1 pt above and below: rows 2 pt apart.
            .listRowInsets(EdgeInsets(top: 1, leading: 0, bottom: 1, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

        // Only the rows that have a menu get `.contextMenu`: an empty one
        // still pops on macOS.
        switch item {
        case .students:
            row.contextMenu {
                Button {
                    quickCapture?.newStudent()
                } label: {
                    Label("New Student", systemImage: "person.badge.plus")
                }
            }
        case .work:
            row.contextMenu {
                Button {
                    quickCapture?.newWork()
                } label: {
                    Label("New Work…", systemImage: SFSymbol.Action.plusCircle)
                }
            }
        case .lessons:
            row.contextMenu {
                Button {
                    quickCapture?.newLesson()
                } label: {
                    Label("New Lesson", systemImage: SFSymbol.Action.plusCircle)
                }
            }
        default:
            row
        }
    }
    #endif

    /// The visionOS sidebar (iOS uses `RootAdaptiveTabs` instead).
    var visionOSSidebar: some View {
        List {
            ForEach(RootView.NavigationGroup.all) { group in
                Section {
                    ForEach(group.items) { item in
                        Button { selection = item } label: {
                            Label(item.displayName, systemImage: item.icon)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(item.accessibilityHint)
                    }
                }
            }
        }
    }
}

// MARK: - Style A pieces

/// A small uppercase section heading in the secondary color (Coming up).
struct SidebarHeading: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .textCase(.uppercase)
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The thin line between the sidebar's groups: a 17 pt slot, the line inset
/// 10 pt each side.
struct SidebarRule: View {
    var body: some View {
        Divider()
            .padding(.horizontal, 10)
            .frame(height: 17)
            .accessibilityHidden(true)
    }
}

/// The class and the school year on one line at the sidebar's foot,
/// "My Class ⌄ · 2026–27 ⌄": two menus, each its own VoiceOver control.
struct SidebarClassAndYear: View {
    let workspaceStore: ClassroomWorkspaceStore
    let switchClassroom: (ClassroomWorkspace) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ClassroomWorkspacePicker(
                workspaceStore: workspaceStore,
                choose: switchClassroom,
                inSidebar: true
            )
            .fixedSize()
            Text(verbatim: "·")
                .font(.scaled(.footnote, mac: 13))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            SchoolYearPicker(style: .sidebar)
        }
        .lineLimit(1)
    }
}

/// A sidebar row: a grey icon in a fixed-width column so every name lines up,
/// the name in ink at 14 pt. The selected row sits on a soft accent tint, its
/// name bold and its icon in the accent; no card, no shadow.
struct SidebarRowLabel: View {
    let item: RootView.NavigationItem
    let isSelected: Bool
    /// The icon column, scaled with the text size.
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 20

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: item.icon)
                .foregroundStyle(isSelected ? AnyShapeStyle(Garden.accent) : AnyShapeStyle(.secondary))
                .frame(width: iconWidth)
                // VoiceOver reads the row's name, not the symbol's.
                .accessibilityHidden(true)
            Text(item.displayName)
                .fontWeight(isSelected ? .semibold : .regular)
                .foregroundStyle(Garden.ink)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .font(.scaled(.body, mac: 14))
        .padding(.horizontal, 10)
        .frame(minHeight: 32)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Garden.sidebarSelection)
            }
        }
        .contentShape(Rectangle())
    }
}
