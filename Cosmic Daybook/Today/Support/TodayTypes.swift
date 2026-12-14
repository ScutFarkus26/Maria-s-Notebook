// TodayTypes.swift
// Shared types used by TodayViewModel and related components.

import Foundation

// MARK: - Schedule Item Types

/// Data structure for a scheduled check-in (CDWorkCheckIn with .scheduled status).
/// Uses CDWorkCheckIn for scheduled work check-ins.
struct ScheduledWorkItem: Identifiable {
    let work: CDWorkModel
    let checkIn: CDWorkCheckIn
    var id: UUID { checkIn.id ?? UUID() }
}

/// Data structure for a stale follow-up (implicit CDWorkModel aging).
struct FollowUpWorkItem: Identifiable {
    let work: CDWorkModel
    let daysSinceTouch: Int
    var id: UUID { work.id ?? UUID() }
}

// MARK: - Agenda Item Types

/// The kind of item that can appear in the unified Today agenda.
/// `meeting`: a booked meeting in the running order (`TodayRunningOrder`).
/// `afternoonStart`: the saved order's marker for the Afternoon heading.
enum AgendaItemType: String, Codable, Sendable {
    case lesson
    case meeting
    case afternoonStart
    case scheduledWork
    case followUp
    case groupedScheduledWork
    case groupedFollowUp
}

/// A unified wrapper for items in the Today agenda.
/// Represents a lesson, a booked meeting, or a work item (scheduled check-in or follow-up).
/// Grouped variants merge multiple students' work from the same lesson into one row.
enum AgendaItem: Identifiable {
    case lesson(CDLessonAssignment)
    case meeting(CDScheduledMeeting)
    /// A meeting held today, dimmed in its place (plan "Meetings at times").
    /// Never saved in the day's order.
    case metMeeting(CDStudentMeeting)
    case scheduledWork(ScheduledWorkItem)
    case followUp(FollowUpWorkItem)
    case groupedFollowUp([FollowUpWorkItem])

    var id: UUID {
        switch self {
        case .lesson(let sl): return sl.id ?? UUID()
        case .meeting(let meeting): return meeting.id ?? UUID()
        case .metMeeting(let meeting): return meeting.id ?? UUID()
        case .scheduledWork(let item): return item.id
        case .followUp(let item): return item.id
        case .groupedFollowUp(let items): return items.first?.id ?? UUID()
        }
    }

    var itemType: AgendaItemType {
        switch self {
        case .lesson: return .lesson
        case .meeting, .metMeeting: return .meeting
        case .scheduledWork: return .scheduledWork
        case .followUp: return .followUp
        case .groupedFollowUp: return .groupedFollowUp
        }
    }
}

// MARK: - Attendance Summary

/// Lightweight counts shown in the Today header.
struct AttendanceSummary: Equatable {
    var presentCount: Int = 0
    var tardyCount: Int = 0
    var absentCount: Int = 0
    var leftEarlyCount: Int = 0
}

// MARK: - Level Filter

/// Filter for Lower/Upper/Adolescent/All levels. Used to reduce the visible items across sections.
enum LevelFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case lower = "Lower"
    case upper = "Upper"
    case adolescent = "Adolescent"

    var id: String { rawValue }

    func matches(_ level: CDStudent.Level) -> Bool {
        switch self {
        case .all: return true
        case .lower: return level == .lower
        case .upper: return level == .upper
        case .adolescent: return level == .adolescent
        }
    }
}
