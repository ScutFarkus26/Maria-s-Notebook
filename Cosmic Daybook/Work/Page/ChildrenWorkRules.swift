// ChildrenWorkRules.swift
// The rules the Work page goes by (2026-12-10): which chip shows what, which
// group an item sits in, what its three buttons log, and which open work is
// old enough for the clear-out banner. Pure: no fetches, no saves, so the
// page, the clear-out sheet, the later printout and the tests agree.
// Plan: docs/Plans/Plan - Work page.md

import Foundation

nonisolated enum ChildrenWorkRules {

    // MARK: - Filter chips

    /// All / Practice / Follow-up / Reports / Projects / Book club.
    enum Filter: String, CaseIterable, Identifiable, Sendable {
        case all, practice, followUp, reports, projects, bookClub

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: "All"
            case .practice: "Practice"
            case .followUp: "Follow-up"
            case .reports: "Reports"
            case .projects: "Projects"
            case .bookClub: "Book club"
            }
        }

        /// Whether work of `kind` shows under this chip. Untagged work is
        /// Practice, as everywhere else (`CDWorkModel.displayKind`).
        func matches(_ kind: WorkKind?) -> Bool {
            let kind = kind ?? .practiceLesson
            switch self {
            case .all: return true
            case .practice: return kind == .practiceLesson
            case .followUp: return kind == .followUpAssignment
            case .reports: return kind == .report
            case .projects: return kind == .research
            case .bookClub: return kind == .bookClub
            }
        }
    }

    // MARK: - Groups

    /// The two groups a child's work sits in.
    enum Group: String, CaseIterable, Identifiable, Sendable {
        /// Practice and follow-up: work that follows a lesson.
        case afterLessons
        /// Reports, projects and book club: work that moves through stages.
        case longerWork

        var id: String { rawValue }

        var title: String {
            switch self {
            case .afterLessons: "After lessons"
            case .longerWork: "Longer work"
            }
        }

        init(kind: WorkKind?) {
            switch kind ?? .practiceLesson {
            case .practiceLesson, .followUpAssignment: self = .afterLessons
            case .research, .report, .bookClub: self = .longerWork
            }
        }
    }

    /// The tag an item wears: "Practice", "Follow-up", "Report", "Project",
    /// "Book club".
    static func tag(for kind: WorkKind?) -> String {
        switch kind ?? .practiceLesson {
        case .practiceLesson: "Practice"
        case .followUpAssignment: "Follow-up"
        case .report: "Report"
        case .research: "Project"
        case .bookClub: "Book club"
        }
    }

    // MARK: - The three buttons

    /// Done / Keep practicing / Set aside: the words on the buttons, and the
    /// status each one logs through `WorkLogService`. All three close the
    /// work, so it leaves the page with Undo in the toast. Set aside is
    /// Incomplete rather than resting: a resting row stays open, so the
    /// clear-out banner would never empty, and resting isn't logged (no Undo).
    enum Action: String, CaseIterable, Identifiable, Sendable {
        case done, keepPracticing, setAside

        var id: String { rawValue }

        var title: String {
            switch self {
            case .done: "Done"
            case .keepPracticing: "Keep practicing"
            case .setAside: "Set aside"
            }
        }

        var status: WorkStatus {
            switch self {
            case .done: .done
            case .keepPracticing: .keepPracticing
            case .setAside: .incomplete
            }
        }

        /// The toast after it's logged: "Marked done", "Set aside: 3 items".
        func toast(count: Int) -> String {
            let verb: String = switch self {
            case .done: "Marked done"
            case .keepPracticing: "Marked keep practicing"
            case .setAside: "Set aside"
            }
            return count == 1 ? verb : "\(verb): \(count) items"
        }
    }

    // MARK: - Old work

    /// The day open work counts as old before: November 1 of the school year
    /// in progress. From November to July that is the last November 1; from
    /// August to October this year's hasn't come yet, so nothing is old (a
    /// cutoff still ahead would have made today's work old).
    static func oldCutoff(now: Date, calendar: Calendar) -> Date {
        let parts = calendar.dateComponents([.year, .month], from: now)
        let month = parts.month ?? 12
        if (8...10).contains(month) { return .distantPast }
        let year = (parts.year ?? 2000) - (month >= 11 ? 0 : 1)
        return calendar.date(from: DateComponents(year: year, month: 11, day: 1)) ?? .distantPast
    }

    /// The day the work was given: `assignedAt`, else `createdAt`. Due dates
    /// don't count.
    static func givenOn(assignedAt: Date?, createdAt: Date?) -> Date? {
        assignedAt ?? createdAt
    }

    /// Whether work given on `givenOn` is old. Undated work isn't.
    static func isOld(givenOn: Date?, cutoff: Date) -> Bool {
        guard let givenOn else { return false }
        return givenOn < cutoff
    }

    /// The banner: "7 items from September and October are still open", or
    /// "from before November" when any of them is from another month.
    static func bannerText(givenOn days: [Date], calendar: Calendar) -> String {
        let count = days.count
        let months = Set(days.map { calendar.component(.month, from: $0) })
        let when = months.isSubset(of: [9, 10]) ? "from September and October" : "from before November"
        return count == 1 ? "1 item \(when) is still open" : "\(count) items \(when) are still open"
    }

    /// "Started in October": the mark an old item wears.
    static func startedLine(givenOn: Date, calendar: Calendar) -> String {
        // Month names in the device's language: a calendar made without a
        // locale names them "M10".
        let month = Calendar.current.monthSymbols[calendar.component(.month, from: givenOn) - 1]
        return "Started in \(month)"
    }
}
