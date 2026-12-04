// SelectedStudentChipsRow.swift
// Shared horizontal row of selected-student chips with remove buttons, drawn
// with the shared `StudentChip`. Used by the note editor and the checklist
// filter bar; the label is parameterized.

import SwiftUI
import CoreData

struct SelectedStudentChipsRow: View {
    let students: [CDStudent]
    var label: (CDStudent) -> String = { $0.shortName }
    let onRemove: (CDStudent) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AppTheme.Spacing.small) {
                ForEach(students, id: \.objectID) { student in
                    StudentChip(
                        label(student),
                        tint: .accentColor,
                        foreground: .label,
                        onRemove: { onRemove(student) }
                    )
                }
            }
            .padding(.vertical, AppTheme.Spacing.xxsmall)
        }
    }
}
