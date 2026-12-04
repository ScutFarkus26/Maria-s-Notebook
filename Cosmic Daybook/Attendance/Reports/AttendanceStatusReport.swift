import SwiftUI
import CoreData

/// The per-status wording and colors that distinguish the absence report from
/// the tardy report. Everything else about the two sheets is identical.
struct AttendanceStatusReportConfig {
    /// The attendance status whose records are counted.
    let status: AttendanceStatus
    /// Navigation title of the sheet.
    let title: String
    /// Color of the "Students" summary chip value.
    let studentsChipColor: Color
    /// Color of the per-student count in the results list.
    let countColor: Color
    /// Summary-chip label when the total is exactly one (e.g. "Absence").
    let totalSingularLabel: String
    /// Summary-chip label otherwise (e.g. "Total Absences").
    let totalPluralLabel: String
    /// Lower-case row unit when the count is exactly one (e.g. "absence").
    let rowSingularLabel: String
    /// Lower-case row unit otherwise (e.g. "absences").
    let rowPluralLabel: String
    /// Empty-state title (e.g. "No Absences").
    let emptyTitle: String
    /// Empty-state description.
    let emptyDescription: String

    static let absence = AttendanceStatusReportConfig(
        status: .absent,
        title: "Absence Report",
        studentsChipColor: .red,
        countColor: AppColors.destructive,
        totalSingularLabel: "Absence",
        totalPluralLabel: "Total Absences",
        rowSingularLabel: "absence",
        rowPluralLabel: "absences",
        emptyTitle: "No Absences",
        emptyDescription: "No absences recorded in the selected range."
    )

    static let tardy = AttendanceStatusReportConfig(
        status: .tardy,
        title: "Tardy Report",
        studentsChipColor: .orange,
        countColor: AppColors.warning,
        totalSingularLabel: "Tardy",
        totalPluralLabel: "Total Tardies",
        rowSingularLabel: "tardy",
        rowPluralLabel: "tardies",
        emptyTitle: "No Tardies",
        emptyDescription: "No tardies recorded in the selected range."
    )

    /// Whether `record` counts in this report: its status, except that a
    /// tardy also counts a late arrival who has since left early
    /// (`cameLate`), who used to drop out of the tardy report.
    func counts(_ record: CDAttendanceRecord) -> Bool {
        status == .tardy ? record.cameLate : record.status == status
    }

    /// This report's figure in a child's tally: her absences, or her late
    /// arrivals (left early after coming late included, as `counts` has it).
    func count(in tally: AttendanceTally) -> Int {
        status == .tardy ? tally.late : tally.absent
    }
}

/// Sheet showing per-student counts of one attendance status over a selected
/// date range. `AttendanceAbsenceReport` and `AttendanceTardyReport` are thin
/// wrappers that supply the config.
struct AttendanceStatusReport: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dependencies) private var dependencies

    let config: AttendanceStatusReportConfig

    // Active-in-range, not enrolled-only: former students must keep appearing in
    // reports covering the period they were part of the class.
    private var students: [CDStudent] {
        let start = AppCalendar.startOfDay(startDate)
        let dayAfterEnd = AppCalendar.shared.date(byAdding: .day, value: 1, to: AppCalendar.startOfDay(endDate))
            ?? AppCalendar.startOfDay(endDate)
        return Self.reportStudents(
            dependencies.roster.all, in: DateRange(start: start, end: dayAfterEnd), testStudents: testStudents
        )
    }

    @TestStudentVisibility private var testStudents

    /// The children the report counts: everyone active during `range`, former
    /// students included, with the hidden test students left out (bug hunt
    /// 2026-10-12, #51).
    static func reportStudents(
        _ roster: [CDStudent], in range: DateRange, testStudents: TestStudentVisibility.Value
    ) -> [CDStudent] {
        TestStudentsFilter.filterVisible(
            roster.filterActive(in: range), show: testStudents.show, namesRaw: testStudents.namesRaw
        )
    }

    // Default range: last 30 days
    @State private var startDate: Date = AppCalendar.startOfDay(
        AppCalendar.addingDays(-30, to: Date())
    )
    @State private var endDate: Date = AppCalendar.startOfDay(Date())

    /// Called once at the top of `body`. This was a computed property read
    /// six times per body pass (directly and via the total), each read
    /// re-running the ranged fetch, the per-day dedup, and the sort — and the
    /// body re-evaluates on every date-picker change.
    private func computeRows() -> [AttendanceStatusReportRow] {
        guard startDate <= endDate else { return [] }
        let range = AppCalendar.startOfDay(startDate)...AppCalendar.startOfDay(endDate)
        return Self.rows(config: config, students: students, in: range, context: viewContext)
    }

    /// The report's rows for `range`: each of `students` with at least one
    /// of `config`'s marks, most first, counted by the tallies' rule
    /// (`AttendanceTallies`): only on school days she was in the class, so
    /// a day made a day off after it was marked drops out.
    static func rows(
        config: AttendanceStatusReportConfig,
        students: [CDStudent],
        in range: ClosedRange<Date>,
        context: NSManagedObjectContext
    ) -> [AttendanceStatusReportRow] {
        let request = CDFetchRequest(CDAttendanceRecord.self)
        request.predicate = NSPredicate(
            format: "date >= %@ AND date <= %@", range.lowerBound as NSDate, range.upperBound as NSDate
        )
        let tallies = AttendanceTallies.tallies(
            records: context.safeFetch(request).deduplicatedPerStudentDay(),
            students: students,
            days: AttendanceTallies.days(in: range),
            daysOff: AttendanceTallies.daysOff(in: range, context: context)
        )
        let rows: [AttendanceStatusReportRow] = students.compactMap { student in
            guard let tally = tallies[student.cloudKitKey] else { return nil }
            let count = config.count(in: tally)
            guard count > 0 else { return nil }
            return AttendanceStatusReportRow(student: student, count: count, daysEnrolled: tally.daysEnrolled)
        }
        return rows.sorted { $0.count > $1.count }
    }

    var body: some View {
        let rows = computeRows()
        let total = rows.reduce(0) { $0 + $1.count }
        return NavigationStack {
            VStack(spacing: 0) {
                // Date range pickers
                dateRangeSection
                    .padding(.horizontal, AppTheme.Spacing.lg)
                    .padding(.vertical, AppTheme.Spacing.md)

                Divider()

                // Summary chip
                summaryBar(rows: rows, total: total)

                Divider()

                // Results list
                if rows.isEmpty {
                    emptyState
                } else {
                    resultsList(rows)
                }
            }
            .navigationTitle(config.title)
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
        #else
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        #endif
    }

    // MARK: - Date Range Section

    private var dateRangeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Date Range")
                .font(.headline)

            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("From")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    DatePicker("From", selection: $startDate, in: ...endDate, displayedComponents: .date)
                        .labelsHidden()
                }

                Image(systemName: SFSymbol.Arrow.right)
                    .foregroundStyle(.secondary)
                    .font(.caption)

                VStack(alignment: .leading, spacing: 4) {
                    Text("To")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    DatePicker("To", selection: $endDate, in: startDate..., displayedComponents: .date)
                        .labelsHidden()
                }

                Spacer()

                // Quick range presets
                Menu {
                    Button("Last 7 Days") { applyPreset(days: 7) }
                    Button("Last 30 Days") { applyPreset(days: 30) }
                    Button("Last 90 Days") { applyPreset(days: 90) }
                    Divider()
                    Button("This School Year") { applyCurrentSchoolYearPreset() }
                    if let range = dependencies.schoolYearStore.activeRange,
                       !dependencies.schoolYearStore.isCurrentYearSelected {
                        Button("Match viewing: \(dependencies.schoolYearStore.menuButtonLabel)") {
                            applyLensPreset(range)
                        }
                    }
                } label: {
                    Label("Preset", systemImage: "calendar.badge.clock")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    // MARK: - Summary Bar

    private func summaryBar(rows: [AttendanceStatusReportRow], total: Int) -> some View {
        HStack(spacing: AppTheme.Spacing.lg) {
            summaryChip(
                value: rows.count,
                label: rows.count == 1 ? "Student" : "Students",
                color: config.studentsChipColor
            )
            summaryChip(
                value: total,
                label: total == 1 ? config.totalSingularLabel : config.totalPluralLabel,
                color: .blue
            )
            Spacer()
        }
        .padding(.horizontal, AppTheme.Spacing.lg)
        .padding(.vertical, AppTheme.Spacing.md)
    }

    private func summaryChip(value: Int, label: String, color: Color) -> some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            Text("\(value)")
                .font(.system(.title2, design: .rounded).weight(.bold))
                .foregroundStyle(color)
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Results List

    private func resultsList(_ rows: [AttendanceStatusReportRow]) -> some View {
        List {
            ForEach(rows) { row in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.student.fullName)
                            .font(.body)
                        Text("\(row.student.level.shortTitle) · \(row.daysEnrolled) school days")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(row.count)")
                        .font(.system(.title3, design: .rounded).weight(.semibold))
                        .foregroundStyle(config.countColor)
                        .frame(minWidth: 32, alignment: .trailing)
                    Text(row.count == 1 ? config.rowSingularLabel : config.rowPluralLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
            }
        }
        .listStyle(.plain)
    }

    // MARK: - Empty State

    private var emptyState: some View {
        ContentUnavailableView(
            config.emptyTitle,
            systemImage: "checkmark.seal",
            description: Text(config.emptyDescription)
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Helpers

    private func applyPreset(days: Int) {
        endDate = AppCalendar.startOfDay(Date())
        startDate = AppCalendar.startOfDay(
            AppCalendar.addingDays(-days, to: Date())
        )
    }

    private func applyCurrentSchoolYearPreset() {
        endDate = AppCalendar.startOfDay(Date())
        startDate = AppCalendar.startOfDay(FloridaGradeCalculator.schoolYearStart())
    }

    /// Snap the report range to the globally-selected school-year lens (a specific year or cycle).
    private func applyLensPreset(_ range: DateRange) {
        startDate = AppCalendar.startOfDay(range.start)
        endDate = AppCalendar.startOfDay(AppCalendar.addingDays(-1, to: range.end))
    }
}

// MARK: - Supporting Types

/// One child's line in an absence or tardy report.
struct AttendanceStatusReportRow: Identifiable {
    let id: UUID = UUID()
    let student: CDStudent
    let count: Int
    /// The school days she was in the class over the range.
    let daysEnrolled: Int
}

// The `#Preview` closure is expanded and type-checked in every compiler job
// for the module; a private view is checked once, in this file's job.
private struct AttendanceStatusReportPreview: View {
    var body: some View {
        AttendanceStatusReport(config: .absence)
            .previewEnvironment()
    }
}

#Preview("Absence") {
    AttendanceStatusReportPreview()
}

private struct AttendanceStatusReportPreview2: View {
    var body: some View {
        AttendanceStatusReport(config: .tardy)
            .previewEnvironment()
    }
}

#Preview("Tardy") {
    AttendanceStatusReportPreview2()
}
