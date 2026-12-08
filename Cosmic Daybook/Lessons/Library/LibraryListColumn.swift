// LibraryListColumn.swift
// The library's middle column (plan "Library essentials", Step 5): a
// strand's notes pinned under "Read first · not part of any record", then
// its lessons numbered under their section headings; or this week's Up next
// lessons by subject; or search results. Arrow keys move the selection (the
// list's own), Space previews the pages, a drag reorders the strand.

import CoreData
import SwiftUI

struct LibraryListColumn: View {
    let model: LibraryModel
    @Binding var selection: UUID?
    @Binding var chip: LibraryChip?
    /// Search results, when a search is on.
    let searchResults: [CDLesson]?
    let onPreview: () -> Void
    /// A row dragged onto another of its strand: moved, then target.
    let onMove: (UUID, UUID) -> Void
    let rowMenu: (CDLesson) -> AnyView

    var body: some View {
        VStack(spacing: 0) {
            LibraryListTitle(title: title, subtitle: subtitle)
                .padding(.horizontal, 14)
                .padding(.top, 12)
            if searchResults == nil {
                LessonsFilterChipBar(chip: $chip)
            }
            Divider()
            list
            #if os(macOS)
            Divider()
            Text("Arrow keys move · Space previews the pages · drag to reorder")
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            #endif
        }
    }

    private var title: String {
        if searchResults != nil { return "Search" }
        switch model.source {
        case .upNext: return "Up next"
        case .noPages: return "No pages yet"
        case .areaNotes, .strand: return model.content?.title ?? ""
        case .openStrands: return "Open strands"
        case nil: return "Lessons"
        }
    }

    private var subtitle: String {
        if let searchResults {
            return searchResults.count == 1 ? "1 lesson found" : "\(searchResults.count) lessons found"
        }
        switch model.source {
        case .upNext: return "What the rotation will ask for this week, by subject"
        case .noPages: return "This week's Up next lessons with no pages yet"
        case .areaNotes(let area): return "\(area) · not part of any record"
        case .strand(let area, _): return [area, model.content?.countLine].compactMap(\.self).joined(separator: " · ")
        case .openStrands(let area): return area
        case nil: return "Choose a strand"
        }
    }

    @ViewBuilder
    private var list: some View {
        List(selection: $selection) {
            if let searchResults {
                ForEach(searchResults, id: \.objectID) { lesson in
                    LibrarySearchRow(lesson: lesson)
                        .lessonTag(lesson.id)
                        .contextMenu { rowMenu(lesson) }
                }
            } else {
                switch model.source {
                case .upNext, .noPages:
                    upNextSections
                default:
                    strandSections
                }
            }
        }
        .onKeyPress(.space) {
            guard selection != nil else { return .ignored }
            onPreview()
            return .handled
        }
        .overlay {
            if isEmpty {
                ContentUnavailableView(emptyTitle, systemImage: "books.vertical", description: Text(emptyMessage))
            }
        }
    }

    @ViewBuilder
    private var upNextSections: some View {
        ForEach(model.upNextGroups(for: model.source ?? .upNext, chip: chip)) { group in
            Section {
                ForEach(group.entries) { entry in
                    LibraryUpNextRow(entry: entry)
                        .lessonTag(entry.row.lessonID)
                        .contextMenu { rowMenu(entry.row.lesson) }
                }
            } header: {
                LibraryListHeading(
                    title: group.subject.title + (group.entries.first?.isWhenReady == true ? " · when ready" : "")
                )
            }
        }
    }

    @ViewBuilder
    private var strandSections: some View {
        if let content = model.content {
            if !content.notes.isEmpty {
                Section {
                    ForEach(content.notes) { row in
                        LibraryLessonRow(row: row)
                            .lessonTag(row.lessonID)
                            .listRowBackground(Color.brown.opacity(0.08))
                            .contextMenu { rowMenu(row.lesson) }
                    }
                } header: {
                    LibraryListHeading(
                        title: content.bands.isEmpty ? "Notes for you · not part of any record"
                            : "Read first · not part of any record",
                        isNotes: true
                    )
                }
            }
            ForEach(content.bands(keeping: chip)) { band in
                Section {
                    ForEach(band.rows) { row in
                        LibraryLessonRow(row: row, isWholeClass: content.isWholeClass)
                            .lessonTag(row.lessonID)
                            .contextMenu { rowMenu(row.lesson) }
                    }
                    .onMove { offsets, destination in move(offsets, to: destination, in: band.rows) }
                } header: {
                    LibraryListHeading(title: band.name.isEmpty ? (band.index == 0 ? "Lessons" : "Other") : band.name)
                }
            }
        }
    }

    /// SwiftUI's drop position as "moved onto target": later lands just
    /// after the target, earlier just before it (`LessonSequenceOrdering`).
    private func move(_ offsets: IndexSet, to destination: Int, in rows: [LibraryModel.Row]) {
        guard let source = offsets.first, let moved = rows[source].lessonID else { return }
        let targetIndex = destination > source ? destination - 1 : destination
        guard rows.indices.contains(targetIndex), targetIndex != source,
              let target = rows[targetIndex].lessonID else { return }
        onMove(moved, target)
    }

    private var isEmpty: Bool {
        if let searchResults { return searchResults.isEmpty }
        switch model.source {
        case .upNext, .noPages: return model.upNextGroups(for: model.source ?? .upNext, chip: chip).isEmpty
        case nil: return true
        default:
            guard let content = model.content else { return true }
            return content.notes.isEmpty && content.bands(keeping: chip).isEmpty
        }
    }

    private var emptyTitle: String {
        if searchResults != nil { return "No Lessons Found" }
        switch model.source {
        case .upNext, .noPages: return chip == nil && model.source == .upNext ? "Nothing Up Next" : "Nothing Here"
        case nil: return "Choose a Strand"
        default: return chip == nil ? "No Lessons Here" : "Nothing Here"
        }
    }

    private var emptyMessage: String {
        if searchResults != nil { return "Try other words." }
        if chip != nil { return "No lesson here matches “\(chip?.title ?? "")”. Tap the chip again to see them all." }
        switch model.source {
        case .upNext: return "Up next has no lessons for the class this week."
        case .noPages: return "Every lesson up next this week has pages."
        case nil: return "Pick an album's strand on the left."
        default: return "This strand has no lessons yet."
        }
    }
}

private extension View {
    /// The row's tag for the list's selection. It must be a plain UUID:
    /// List(selection: Binding<UUID?>) only matches tags of exactly UUID, so
    /// tagging with the optional `lesson.id` made every row silently
    /// unselectable (clicking a lesson left "No Lesson Open").
    @ViewBuilder
    func lessonTag(_ id: UUID?) -> some View {
        if let id {
            tag(id)
        } else {
            selectionDisabled()
        }
    }
}

/// A search result: the lesson and where it is filed.
struct LibrarySearchRow: View {
    let lesson: CDLesson

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(LibraryLessonRow.name(lesson))
                .foregroundStyle(lesson.isTeacherNote ? Color.brown : Color.primary)
                .lineLimit(2)
            Text("\(lesson.area) › \(LibraryModel.strandTitle(lesson.sequence))")
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.vertical, 2)
    }
}
