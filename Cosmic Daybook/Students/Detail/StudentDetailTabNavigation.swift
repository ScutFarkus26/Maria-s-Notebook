// StudentDetailTabNavigation.swift
// Tab navigation component extracted from StudentDetailView

import SwiftUI
import CoreData

/// The three tabs of a child's page (students essentials 2026-12-03, item 15):
/// what is happening now, her learning, and what has been noticed and said
/// about her. Meetings and developmental characteristics live under Notes
/// (`StudentNotesWorkspace.Mode`), not as tabs of their own.
enum StudentWorkspaceSection: String, CaseIterable, Identifiable {
    case overview
    case learning
    case notes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: "Overview"
        case .learning: "Learning"
        case .notes: "Notes"
        }
    }

    /// Reads a stored tab from any earlier version: the four-section page's
    /// Observe and Meetings and the eight-tab page's Notes and Developmental
    /// Traits open Notes; its Progress, History and Year Plan open Learning;
    /// anything else (Files included) opens Overview.
    static func migrating(storedValue: String) -> StudentWorkspaceSection {
        switch storedValue {
        case "notes", "observe", "meetings", "developmentalTraits": return .notes
        case "learning", "progress", "history", "yearPlan": return .learning
        default: return .overview
        }
    }

    /// Where Notes opens for a stored tab: Meetings for the old Meetings
    /// tab, Characteristics for the old Developmental Traits tab, else the
    /// observations.
    static func notesMode(storedValue: String) -> StudentNotesWorkspace.Mode {
        switch storedValue {
        case "meetings": return .meetings
        case "developmentalTraits": return .characteristics
        default: return .observations
        }
    }
}

/// The tabs as one segmented control: three short names fit on a phone too.
struct StudentWorkspaceSectionPicker: View {
    @Binding var selectedSection: StudentWorkspaceSection

    var body: some View {
        Picker("Student section", selection: $selectedSection) {
            ForEach(StudentWorkspaceSection.allCases) { section in
                Text(section.title).tag(section)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityLabel("Student section")
    }
}
