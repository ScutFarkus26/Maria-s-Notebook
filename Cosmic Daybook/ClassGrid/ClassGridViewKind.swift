// ClassGridViewKind.swift
// The Class Grid's two views: the Checklist's grid and tools, and By Strand
// (plan "Library essentials", Step 7), a row per child and a column per strand.
// One switch picks between them: a segmented control in the Mac toolbar, tabs
// under the title on iPad and iPhone. Three Years (the old class Three-Year
// View) and Children (the old Progress Dashboard) folded into By Strand on
// 2026-12-04; Recall (the old Lesson Recall) was taken out on 2026-11-21.

import Foundation

/// What a search field looks through. A search typed for one kind means nothing
/// to another (a child's name is no lesson), so the grid empties it when the
/// field it shows looks through something else.
nonisolated enum ClassGridSearchTarget: Hashable, Sendable {
    case lessons
    case children
}

nonisolated enum ClassGridViewKind: String, CaseIterable, Identifiable, Hashable, Sendable {
    case checklist
    case byStrand

    var id: String { rawValue }

    /// The switch's label: a noun, no icon (HIG, segmented controls).
    var title: String {
        switch self {
        case .checklist: "Checklist"
        case .byStrand: "By Strand"
        }
    }

    /// What the view's search field looks through: lessons on the Checklist,
    /// children on By Strand.
    func searchTarget(isRegular: Bool) -> ClassGridSearchTarget? {
        switch self {
        case .checklist: .lessons
        case .byStrand: .children
        }
    }

    /// The view an old destination opens on. The Class Grid lives at the
    /// Checklist's destination; Three-Year View and Progress Dashboard are
    /// aliases of it (Phase 11), and each opens the Class Grid on By Strand,
    /// which replaced the views they opened, through `NavigationItem.landing`.
    /// Lesson Recall, an alias too, opens it as it is (Recall was taken out on
    /// 2026-11-21).
    static func opening(_ item: RootView.NavigationItem) -> ClassGridViewKind? {
        switch item {
        case .planningChecklist: .checklist
        case .curriculumMap, .progressDashboard: .byStrand
        default: nil
        }
    }
}
