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
    /// VoiceOver work as in any sidebar; each row's background lays sidebar
    /// paper over the list's own highlight and the selected row draws its
    /// tint, so one highlight shows whether the sidebar, the page or another
    /// window has the focus.
    var macOSSidebar: some View {
        List(selection: listSelection) {
            ForEach(Array(RootView.NavigationGroup.sidebarGroups.enumerated()), id: \.element.id) { index, group in
                if index > 0 {
                    // Not selectable, and hidden from VoiceOver: the arrow
                    // keys and VoiceOver pass it by.
                    SidebarRule()
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .selectionDisabled()
                        .accessibilityHidden(true)
                }
                ForEach(group.items) { item in
                    sidebarRow(item)
                }
            }
            // Coming up, set apart from the rows: not selectable, so the
            // arrow keys pass it by (its lines stay buttons for VoiceOver).
            SidebarComingUpPanel { selection = .settings }
                // 14 pt, then the line's 17 pt slot: the heading sits about 30 pt
                // below Lessons.
                .listRowInsets(EdgeInsets(top: 14, leading: 0, bottom: 4, trailing: 0))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .selectionDisabled()
        }
        .listStyle(.sidebar)
        // The list's own highlight, hidden under the rows' backgrounds, in
        // the same tint in case an edge of it shows.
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

    /// The list's selection is the row it highlights: an alias (Meetings,
    /// the Class Grid, …) selects its canonical row, so ↑/↓ start from the
    /// row that's lit.
    private var listSelection: Binding<RootView.NavigationItem> {
        Binding(
            get: { Self.listRow(for: selection) },
            set: { selection = $0 }
        )
    }

    /// A row pinned below the list (Settings): a button drawn like the rows.
    private func pinnedRow(_ item: RootView.NavigationItem) -> some View {
        let isSelected = Self.listRow(for: selection) == item
        return Button { selection = item } label: {
            SidebarRowLabel(item: item, isSelected: isSelected)
                .background {
                    if isSelected { SidebarSelectionFill() }
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(item.accessibilityHint)
    }

    @ViewBuilder
    private func sidebarRow(_ item: RootView.NavigationItem) -> some View {
        let isSelected = Self.listRow(for: selection) == item
        let row = SidebarRowLabel(item: item, isSelected: isSelected)
            .background {
                if isSelected { SidebarSelectionFill() }
            }
            .tag(item)
            .accessibilityHint(item.accessibilityHint)
            // 1 pt above and below: rows 2 pt apart.
            .listRowInsets(EdgeInsets(top: 1, leading: 0, bottom: 1, trailing: 0))
            // Opaque paper over the list's own highlight (grey when the
            // focus is elsewhere), so only the row's fill shows.
            .listRowBackground(Garden.sidebar)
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

    /// The sidebar row that shows `item` selected: its canonical page.
    static func listRow(for item: RootView.NavigationItem) -> RootView.NavigationItem {
        item.canonical
    }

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
/// Where the line doesn't fit (a narrow sidebar, large text) they stack,
/// the class above the year, as before style A.
struct SidebarClassAndYear: View {
    let workspaceStore: ClassroomWorkspaceStore
    let switchClassroom: (ClassroomWorkspace) -> Void

    var body: some View {
        #if os(iOS)
        // Stacked, never ViewThatFits: the iPad sidebar's bottom bar is sized
        // by UIKit's tab outline view while the sidebar slides in, and a
        // ViewThatFits there hit a SwiftUI precondition (crash when the
        // sidebar button was tapped, build 071, 2026-12-14).
        stacked.lineLimit(1)
        #else
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                classPicker
                Text(verbatim: "·")
                    .font(.scaled(.footnote, mac: 13))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                SchoolYearPicker(style: .sidebar)
            }
            stacked
        }
        .lineLimit(1)
        #endif
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 6) {
            classPicker
            SchoolYearPicker(style: .sidebar)
        }
    }

    private var classPicker: some View {
        ClassroomWorkspacePicker(
            workspaceStore: workspaceStore,
            choose: switchClassroom,
            inSidebar: true
        )
        .fixedSize()
    }
}

/// A sidebar row: a grey icon in a fixed-width column so every name lines up,
/// the name in ink at 14 pt. The selected row sits on a soft accent tint
/// (`SidebarSelectionFill`, which the caller adds), its name bold and its
/// icon in the accent; no card, no shadow. In a background window the icon
/// goes grey, as the fill dims.
struct SidebarRowLabel: View {
    let item: RootView.NavigationItem
    let isSelected: Bool
    /// The icon column, scaled with the text size.
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 20
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: item.icon)
                .foregroundStyle(
                    isSelected && appearsActive ? AnyShapeStyle(Garden.accent) : AnyShapeStyle(.secondary)
                )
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
        .contentShape(Rectangle())
    }
}

/// The selected sidebar row's fill: the accent tint, dimmed in a background
/// window. The tint is only 1.2:1 on the sidebar paper, so with Increase
/// Contrast on it gets a 1 pt accent outline (3:1 or more on both).
struct SidebarSelectionFill: View {
    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        shape
            .fill(Garden.sidebarSelection.opacity(appearsActive ? 1 : 0.55))
            .overlay {
                if contrast == .increased {
                    shape.strokeBorder(Garden.accent, lineWidth: 1)
                }
            }
    }
}
