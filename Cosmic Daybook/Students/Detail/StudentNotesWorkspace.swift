// StudentNotesWorkspace.swift
// The Notes tab of a child's page (students essentials 2026-12-03, item 15):
// the observation timeline first, with her meetings and developmental
// characteristics one tap away on a flat segmented control. It replaced the
// Observe section (timeline and characteristics behind a menu) and the
// Meetings tab.

import SwiftUI

struct StudentNotesWorkspace: View {
    /// What Notes shows. Not persisted on its own: the page's stored tab
    /// says where it opens (`StudentWorkspaceSection.notesMode`).
    enum Mode: String, CaseIterable, Identifiable {
        case observations
        case meetings
        case characteristics

        var id: String { rawValue }

        var title: String {
            switch self {
            case .observations: "Observations"
            case .meetings: "Meetings"
            case .characteristics: "Characteristics"
            }
        }
    }

    let student: CDStudent
    @Binding var mode: Mode

    var body: some View {
        VStack(spacing: 0) {
            Picker("Notes view", selection: $mode) {
                ForEach(Mode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel("Notes view")
            .frame(maxWidth: 520)
            .padding(.horizontal, 32)
            .padding(.top, 16)
            .padding(.bottom, 8)

            switch mode {
            case .observations:
                StudentNotesTab(student: student)
            case .meetings:
                ScrollView {
                    StudentMeetingsTab(student: student)
                        .padding(.top, 16)
                        .padding(.horizontal, 32)
                        .padding(.bottom, 24)
                }
            case .characteristics:
                DevelopmentalTraitsView(studentID: student.id ?? UUID())
                    .padding(.horizontal, 32)
                    .padding(.bottom, 24)
            }
        }
    }
}
