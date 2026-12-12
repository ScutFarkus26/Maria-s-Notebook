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
    /// Sidebar style B (2026-12-12): "Daily" over Today, Up next, Work;
    /// "Class" over Students, Lessons; Settings pinned to the bottom under the
    /// class and school-year menus. The selected row is a white card, not the accent fill, so
    /// the rows are buttons rather than the list's own selection.
    var macOSSidebar: some View {
        List {
            ForEach(RootView.NavigationGroup.sidebarGroups) { group in
                Section {
                    ForEach(group.items) { item in
                        sidebarRow(item)
                    }
                } header: {
                    if let heading = group.sidebarHeading {
                        SidebarHeading(title: heading)
                    }
                }
                // Headed sidebar sections would otherwise fold on a click.
                .collapsible(false)
            }
        }
        .listStyle(.sidebar)
        // The Garden look's sidebar paper.
        .scrollContentBackground(.hidden)
        .background(Garden.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                ClassroomWorkspacePicker(
                    workspaceStore: workspaceStore,
                    choose: switchClassroom,
                    inSidebar: true
                )
                .padding(.leading, 10)
                SchoolYearPicker(style: .sidebar)
                    .padding(.leading, 10)
                ForEach(RootView.NavigationGroup.pinnedItems) { item in
                    rowButton(item)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 12)
            .background(Garden.sidebar)
        }
    }

    /// One row: the icon column, the name, and the card when it's selected.
    private func rowButton(_ item: RootView.NavigationItem) -> some View {
        Button { selection = item } label: {
            SidebarRowLabel(item: item, isSelected: selection.canonical == item)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selection.canonical == item ? .isSelected : [])
        .accessibilityHint(item.accessibilityHint)
    }

    @ViewBuilder
    private func sidebarRow(_ item: RootView.NavigationItem) -> some View {
        let row = rowButton(item)
            .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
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
                } header: {
                    if let heading = group.sidebarHeading {
                        SidebarHeading(title: heading)
                    }
                }
            }
        }
    }
}

// MARK: - Style B pieces

/// A small uppercase section heading in the secondary color.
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

/// A sidebar row: the accent icon in a fixed-width column so every name lines
/// up, the name in ink, and a white card with a soft shadow when selected.
struct SidebarRowLabel: View {
    let item: RootView.NavigationItem
    let isSelected: Bool
    /// The icon column, scaled with the text size.
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 22

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: item.icon)
                .foregroundStyle(Garden.accent)
                .frame(width: iconWidth)
            Text(item.displayName)
                .foregroundStyle(Garden.ink)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Garden.card)
                    .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
            }
        }
        .contentShape(Rectangle())
    }
}
