// WholeClassTabs.swift
// The Whole class page's two tabs.

import SwiftUI

/// Notes: the class and group notes.
struct WholeClassNotesTab: View {
    var body: some View {
        ObservationsView()
    }
}

/// Record: the Class Grid.
struct WholeClassRecordTab: View {
    var body: some View {
        ClassGridView()
    }
}
