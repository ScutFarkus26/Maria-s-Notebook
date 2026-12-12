// ClassGridView.swift
// Students › Whole class › Record (slim sidebar, 2026-12-12; once the Class
// Grid, Simplify the app Phase 5): the class against the curriculum, one area
// at a time. The area menu is the title above the grid ("● Math ⌄"), with the
// All marks / Ready lens beside it and the mark key on the right. Each strand
// is a summary row that unfolds to its lessons (the Checklist's rows); the
// separate By Strand view it replaced was removed.
//
// The Whole class page owns the title and the Notes | Record tabs; this view
// brings the search and the children filter.

import CoreData
import SwiftUI

struct ClassGridView: View {
    @Environment(\.managedObjectContext) private var viewContext
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @State private var scope = ClassGridScope()

    /// The Mac and a regular-width iPad show the lens in the title row; an
    /// iPhone keeps its own lens menu by Select.
    private var usesRegularLayout: Bool {
        #if os(macOS)
        true
        #else
        horizontalSizeClass == .regular
        #endif
    }

    var body: some View {
        VStack(spacing: 0) {
            titleRow
            Divider()
            ClassGridChecklistView()
        }
        .environment(scope)
        .onAppear {
            scope.load(context: viewContext)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) { childrenFilter }
        }
        .modifier(ClassGridSearch(scope: scope))
    }

    // MARK: - Title row

    private var titleRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 16) {
                areaMenu
                if usesRegularLayout { lensPicker }
                Spacer(minLength: 12)
                ChecklistMarkKey()
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 16) {
                    areaMenu
                    if usesRegularLayout { lensPicker }
                }
                ChecklistMarkKey()
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private var lensPicker: some View {
        @Bindable var scope = scope
        return ChecklistLensPicker(lens: $scope.checklistLens, readyCount: scope.readyCount)
    }

    /// "● Math ⌄", large: the one area the grid shows.
    private var areaMenu: some View {
        Menu {
            Picker("Area", selection: Binding(
                get: { String?.some(scope.checklistAreaToShow) },
                set: { scope.pick(area: $0) }
            )) {
                ForEach(scope.areas, id: \.self) { area in
                    Text(area).tag(String?.some(area))
                }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(AppColors.color(forArea: scope.checklistAreaToShow))
                    .frame(width: 12, height: 12)
                Text(scope.menuTitle)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Choose a curriculum area")
        .accessibilityLabel("Curriculum area: \(scope.menuTitle)")
    }

    private var childrenFilter: some View {
        @Bindable var scope = scope
        return ChecklistStudentFilterButton(
            studentFilterIDs: $scope.childFilterIDs,
            rosterStudents: scope.roster,
            isToolbarItem: true
        )
    }
}

// MARK: - Mark key

/// The ladder's marks, in the order a lesson climbs them: Ready, Planned,
/// Presented, Practicing, Mastered.
struct ChecklistMarkKey: View {
    static let order: [ChecklistDisplayStatus] = [.ready, .planned, .presented, .practicing, .mastered]

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Self.order, id: \.self) { status in
                HStack(spacing: 4) {
                    ChecklistMark(status: status, size: 12)
                    Text(status.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Key: Ready, Planned, Presented, Practicing, Mastered")
    }
}

// MARK: - Search

/// The toolbar search field, bound to the grid's one search text.
private struct ClassGridSearch: ViewModifier {
    @Bindable var scope: ClassGridScope

    func body(content: Content) -> some View {
        content.searchable(text: $scope.searchText, prompt: Text(scope.searchPrompt))
    }
}
