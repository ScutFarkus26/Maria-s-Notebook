#if os(macOS)
import AppKit
import SwiftUI

/// The Mac roster: one row per child, the open child highlighted, so the
/// arrow keys walk the class and the record beside the table follows.
///
/// Six columns, each read for the whole class at once by the view model:
/// the child, where she is today, her last lesson, her next lesson, when she
/// was last observed on her own, and her open work. Every column sorts.
struct StudentsTableView: View {
    let students: [CDStudent]
    let signals: (UUID) -> StudentSignals
    @Binding var selectedStudentID: UUID?
    let onAddObservation: (CDStudent) -> Void
    let onGiveLesson: (CDStudent) -> Void

    @Environment(\.calendar) private var calendar
    @Environment(\.judaicAddOn) private var addOn
    @State private var sortOrder: [KeyPathComparator<StudentTableRow>] = []

    private var rows: [StudentTableRow] {
        let now = Date()
        let made = students.compactMap { student -> StudentTableRow? in
            guard let id = student.id else { return nil }
            return StudentTableRow(
                student: student, id: id, signals: signals(id), now: now, calendar: calendar,
                includesHebrewBirthdays: addOn.hebrewBirthdays
            )
        }
        // No column chosen: the roster's own order (the sort menu's).
        return sortOrder.isEmpty ? made : made.sorted(using: sortOrder)
    }

    var body: some View {
        let now = Date()
        Table(rows, selection: $selectedStudentID, sortOrder: $sortOrder) {
            TableColumn("Child", value: \.name) { row in
                RosterChildCell(student: row.student, birthdays: row.birthdays)
            }
            .width(min: 180, ideal: 230)

            TableColumn("Today", value: \.todaySortValue) { row in
                RosterTodayCell(presence: row.signals.presence)
            }
            .width(min: 70, ideal: 90)

            TableColumn("Last lesson", value: \.lessonSortValue) { row in
                RosterLessonCell.lastLesson(row.signals, now: now, calendar: calendar)
            }
            .width(min: 130, ideal: 180)

            TableColumn("Up next", value: \.upNextSortValue) { row in
                RosterLessonCell.upNext(row.signals, now: now, calendar: calendar)
            }
            .width(min: 130, ideal: 180)

            TableColumn("Observed", value: \.observedSortValue) { row in
                RosterObservedCell(
                    lastObserved: row.signals.lastObserved, overdue: row.isObservationOverdue,
                    now: now, calendar: calendar
                )
            }
            .width(min: 110, ideal: 130)

            TableColumn("Met", value: \.metSortValue) { row in
                RosterMetCell(status: row.signals.meeting)
            }
            .width(min: 110, ideal: 140)

            TableColumn("Work", value: \.workSortValue) { row in
                RosterWorkCell(openCount: row.signals.openWorkCount)
            }
            .width(min: 55, ideal: 70)
        }
        .contextMenu(forSelectionType: UUID.self) { ids in
            if let id = ids.first, let student = students.first(where: { $0.id == id }) {
                StudentRowMenu(
                    student: student,
                    onAddObservation: { onAddObservation(student) },
                    onGiveLesson: { onGiveLesson(student) }
                )
            }
        }
        .overlay {
            if students.isEmpty {
                ContentUnavailableView("No Students", systemImage: "person.3")
            }
        }
    }
}

/// Former students: who they are and how they left. No signals.
struct FormerStudentsTableView: View {
    let students: [CDStudent]
    @Binding var selectedStudentID: UUID?

    @State private var sortOrder = [KeyPathComparator(\FormerStudentRow.name)]

    private var rows: [FormerStudentRow] {
        students.compactMap { student in
            student.id.map { FormerStudentRow(id: $0, student: student) }
        }
        .sorted(using: sortOrder)
    }

    var body: some View {
        Table(rows, selection: $selectedStudentID, sortOrder: $sortOrder) {
            TableColumn("Child", value: \.name) { row in
                RosterChildCell(student: row.student)
            }
            .width(min: 180, ideal: 260)

            TableColumn("Left", value: \.status) { row in
                Text(row.status)
                    .foregroundStyle(.secondary)
            }
            .width(min: 90, ideal: 120)
        }
        .contextMenu(forSelectionType: UUID.self) { ids in
            if let id = ids.first, let student = students.first(where: { $0.id == id }) {
                StudentRowMenu(student: student)
            }
        }
        .overlay {
            if students.isEmpty {
                ContentUnavailableView("No Former Students", systemImage: "person.3")
            }
        }
    }
}

// Rows are nonisolated so the columns' key paths can sort them; each is
// built on the main actor, with its sort values worked out once.

nonisolated struct FormerStudentRow: Identifiable {
    let id: UUID
    let student: CDStudent
    let name: String
    let status: String

    @MainActor
    init(id: UUID, student: CDStudent) {
        self.id = id
        self.student = student
        name = student.fullName
        status = student.isTransferred ? "Transferred" : "Withdrawn"
    }
}

nonisolated struct StudentTableRow: Identifiable {
    let student: CDStudent
    let id: UUID
    let name: String
    let signals: StudentSignals
    let isObservationOverdue: Bool
    /// "Birthday Tue", "Hebrew birthday Wed" in a birthday week.
    let birthdays: [String]
    /// Here first, then late, left early, absent, and not marked.
    let todaySortValue: Int
    /// Most recent lesson first when ascending; none at all last.
    let lessonSortValue: Int
    /// Soonest first; nothing up next last.
    let upNextSortValue: Date
    let observedSortValue: Date
    let workSortValue: Int
    /// Most overdue first when descending; meetings off last.
    let metSortValue: Int

    @MainActor
    init(
        student: CDStudent, id: UUID, signals: StudentSignals, now: Date, calendar: Calendar,
        includesHebrewBirthdays: Bool = true
    ) {
        self.student = student
        self.id = id
        name = student.fullName
        self.signals = signals
        isObservationOverdue = signals.isObservationOverdue(now: now, calendar: calendar)
        birthdays = RosterSignalText.soonBirthdays(
            of: student, calendar: calendar, today: now, includesHebrew: includesHebrewBirthdays
        )
        switch signals.presence {
        case .here: todaySortValue = 0
        case .late: todaySortValue = 1
        case .leftEarly: todaySortValue = 2
        case .absent: todaySortValue = 3
        case .unmarked: todaySortValue = 4
        }
        lessonSortValue = signals.schoolDaysSinceLesson ?? .max
        upNextSortValue = signals.nextLesson.flatMap(RosterSignalText.nextDay) ?? .distantFuture
        observedSortValue = signals.lastObserved ?? .distantPast
        workSortValue = signals.openWorkCount
        metSortValue = signals.meeting.map { $0.rhythmDays == nil ? Int.min : $0.overdueBy } ?? Int.min
    }
}
#endif
