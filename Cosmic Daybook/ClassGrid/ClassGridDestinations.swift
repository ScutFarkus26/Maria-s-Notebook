// ClassGridDestinations.swift
// The Checklist's old name, kept as a name that opens the grid on its view. The
// sidebar routes the Checklist's destination straight to `ClassGridView`;
// Three-Year View and Progress Dashboard are aliases of it (Phase 11) and land
// on their view through `screenLanding`. (Lesson Recall's went with Recall on
// 2026-11-21.)

import SwiftUI

/// The Checklist's destination (`.planningChecklist`): the Class Grid itself.
struct ClassAreaChecklistView: View {
    let initialView = ClassGridViewKind.checklist

    var body: some View {
        ClassGridView(initialView: initialView)
    }
}
