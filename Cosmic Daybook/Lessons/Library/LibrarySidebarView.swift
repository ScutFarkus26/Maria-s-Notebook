// LibrarySidebarView.swift
// The library's left column (plan "Library essentials", Step 5; mockup board
// 1, and board 7 for "Introduction and notes"): Coming up (Up next, No pages
// yet), then each album with its count, opening to its strands in taught
// order.

import SwiftUI

struct LibrarySidebarView: View {
    let model: LibraryModel
    @Binding var selection: LibrarySource?
    /// Albums opened to show their strands.
    @Binding var expanded: Set<String>

    var body: some View {
        List(selection: $selection) {
            Section("Coming up") {
                LibrarySidebarRow(title: "Up next", count: "\(model.upNextCount)", systemImage: "sparkles")
                    .tag(LibrarySource.upNext)
                LibrarySidebarRow(
                    title: "No pages yet", count: Self.noPagesCount(model), systemImage: "doc.badge.ellipsis",
                    countTint: model.noPagesCount > 0 ? .orange : nil
                )
                .tag(LibrarySource.noPages)
            }
            Section("Albums") {
                ForEach(model.areas) { area in
                    DisclosureGroup(isExpanded: isExpanded(area.name)) {
                        if StrandInterest.isCultural(area.name) {
                            LibrarySidebarRow.openStrands
                                .tag(LibrarySource.openStrands(area: area.name))
                        }
                        if area.notesCount > 0 {
                            LibrarySidebarRow.notes(count: area.notesCount)
                                .tag(LibrarySource.areaNotes(area: area.name))
                        }
                        ForEach(area.strands) { strand in
                            LibrarySidebarRow(title: strand.title, count: "\(strand.count)")
                                .tag(strand.source)
                        }
                    } label: {
                        LibrarySidebarRow(title: area.name, count: "\(area.count)", isArea: true)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .onChange(of: selection, initial: true) { _, source in
            // The chosen strand's album stays open.
            if let area = source?.area { expanded.insert(area) }
        }
    }

    /// "11 of 19".
    static func noPagesCount(_ model: LibraryModel) -> String {
        "\(model.noPagesCount) of \(model.upNextCount)"
    }

    private func isExpanded(_ area: String) -> Binding<Bool> {
        Binding(
            get: { expanded.contains(area) },
            set: { open in
                if open { expanded.insert(area) } else { expanded.remove(area) }
            }
        )
    }
}

/// One sidebar row: a title and a grey count. Plain, so a picture can draw it.
struct LibrarySidebarRow: View {
    let title: String
    let count: String
    var systemImage: String?
    var isArea = false
    var countTint: Color?
    var isNotes = false

    /// "Introduction and notes" at the top of an album.
    static func notes(count: Int) -> LibrarySidebarRow {
        LibrarySidebarRow(
            title: "Introduction and notes", count: "\(count)", systemImage: "note.text", isNotes: true
        )
    }

    /// "Open strands" at the top of a cultural album (Step 6).
    static var openStrands: LibrarySidebarRow {
        LibrarySidebarRow(title: "Open strands", count: "", systemImage: "hand.raised")
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let systemImage {
                Image(systemName: systemImage)
                    .foregroundStyle(isNotes ? Color.brown : Color.accentColor)
                    .frame(width: 18)
            }
            Text(title)
                .fontWeight(isArea ? .semibold : .regular)
                .foregroundStyle(isNotes ? Color.brown : Color.primary)
                // A long strand name wraps to a second line rather than
                // being cut off; "Introduction and notes" fits whole.
                .lineLimit(isNotes ? 1 : 2)
                .minimumScaleFactor(isNotes ? 0.8 : 1)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            Text(count)
                .font(AppTheme.ScaledFont.caption)
                .monospacedDigit()
                .foregroundStyle(countTint ?? .secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
