// StudentNotesTab.swift
// Notes tab content extracted from StudentDetailView

import SwiftUI

struct StudentNotesTab: View {
    let student: CDStudent

    init(student: CDStudent) {
        self.student = student
    }

    var body: some View {
        StudentNotesTimelineView(student: student)
            .padding(.top, 16)
            .padding(.horizontal, 32)
            .padding(.bottom, 24)
    }
}
