// LibrarySource.swift
// What the library's middle column shows, and the chips that narrow it
// (plan "Library essentials", Step 5).

import Foundation

/// What the library's middle column lists: one of the "Coming up" lists, an
/// album's notes for you, one strand, or a cultural album's open strands.
nonisolated enum LibrarySource: Hashable, Sendable {
    /// This week's Up next lessons, by subject.
    case upNext
    /// Those of them with no pages yet.
    case noPages
    /// An area's notes for you that belong to no strand of lessons
    /// ("Introduction and notes" at the top of an album).
    case areaNotes(area: String)
    /// One strand of an area. An empty `name` is the area's lessons filed
    /// under no strand.
    case strand(area: String, name: String)
    /// A cultural album's strands with who asked for them (Step 6, board 4):
    /// Biology, Geography and History (`StrandInterest.isCultural`).
    case openStrands(area: String)

    /// The area the source belongs to, when it has one.
    var area: String? {
        switch self {
        case .upNext, .noPages: nil
        case .areaNotes(let area), .strand(let area, _), .openStrands(let area): area
        }
    }

    // MARK: - Saving the choice

    private static let separator: Character = "\u{1F}"

    /// The choice as one string, for a window's scene storage.
    var storageValue: String {
        switch self {
        case .upNext: "upNext"
        case .noPages: "noPages"
        case .areaNotes(let area): ["notes", area].joined(separator: String(Self.separator))
        case .strand(let area, let name): ["strand", area, name].joined(separator: String(Self.separator))
        case .openStrands(let area): ["open", area].joined(separator: String(Self.separator))
        }
    }

    init?(storageValue: String) {
        let parts = storageValue.split(separator: Self.separator, omittingEmptySubsequences: false).map(String.init)
        switch (parts.first, parts.count) {
        case ("upNext", 1): self = .upNext
        case ("noPages", 1): self = .noPages
        case ("notes", 2): self = .areaNotes(area: parts[1])
        case ("strand", 3): self = .strand(area: parts[1], name: parts[2])
        case ("open", 2): self = .openStrands(area: parts[1])
        default: return nil
        }
    }
}

/// The library's three chips. One at a time; none shows everything.
/// The old chips (Album, Personal, Stories, Has File, Needs Attention) were
/// kept only in the screen's own state, never saved, so no saved value needs
/// mapping.
nonisolated enum LibraryChip: String, CaseIterable, Identifiable, Sendable {
    case hasPages, noPages, planned

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hasPages: "Has pages"
        case .noPages: "No pages yet"
        case .planned: "Planned"
        }
    }

    var systemImage: String {
        switch self {
        case .hasPages: "paperclip"
        case .noPages: "doc.badge.ellipsis"
        case .planned: "calendar"
        }
    }

    /// Whether a lesson with these facts stays on screen.
    func keeps(hasPages: Bool, isPlanned: Bool) -> Bool {
        switch self {
        case .hasPages: hasPages
        case .noPages: !hasPages
        case .planned: isPlanned
        }
    }
}
