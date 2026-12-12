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
    /// Three untitled groups, read as gaps: Today, Up next, Work; Students,
    /// Lessons; Settings (slim sidebar, 2026-12-12).
    var macOSSidebar: some View {
        List(selection: $selection) {
            ForEach(RootView.NavigationGroup.all) { group in
                Section {
                    ForEach(group.items) { item in
                        sidebarRow(item)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        // The Garden look's sidebar paper.
        .scrollContentBackground(.hidden)
        .background(Garden.sidebar)
    }

    @ViewBuilder
    private func sidebarRow(_ item: RootView.NavigationItem) -> some View {
        let row = Label(item.displayName, systemImage: item.icon)
            .contentShape(Rectangle())
            .tag(item)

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
