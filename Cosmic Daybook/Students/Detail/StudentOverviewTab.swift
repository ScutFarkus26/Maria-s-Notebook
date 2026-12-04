// StudentOverviewTab.swift
// Overview tab content extracted from StudentDetailView

import OSLog
import SwiftUI
import CoreData

nonisolated private let logger = Logger.students

struct StudentOverviewTab: View {
    let student: CDStudent
    let isEditing: Bool
    @Binding var draftFirstName: String
    @Binding var draftLastName: String
    @Binding var draftNickname: String
    @Binding var draftBirthday: Date
    @Binding var draftBornAfterSunset: Bool
    /// False while a child with no birthday on file still shows the picker's stand-in date.
    let hasDraftBirthday: Bool
    @Binding var draftLevel: CDStudent.Level
    @Binding var draftStartDate: Date
    @Binding var draftEnrollmentStatus: CDStudent.EnrollmentStatus
    @Binding var draftDateWithdrawn: Date?
    @Binding var workCache: [CDWorkModel]
    @Binding var selectedWorkID: UUID?
    
    let lessonsByID: [UUID: CDLesson]
    let nextLessonsForStudent: [LessonAssignmentSnapshot]
    /// Her next lesson by the roster's rule (`StudentUpNext`), shown above the planned list.
    let upNext: StudentUpNext.NextLesson?
    /// Re-fetches the parent's authoritative work cache after a work mutation, so the
    /// "Working on" list reflects status/due-date changes immediately (the fetch excludes
    /// completed work and recomputes attention state).
    let onWorkChanged: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    @State private var cachedAgeSchoolDays: [UUID: Int] = [:]

    /// Wide panes (macOS / iPad regular) get the dense layout: leading header,
    /// two-column info grid, capped content width. Compact keeps the centered look.
    private var isRegularWidth: Bool {
        #if os(macOS)
        true
        #else
        horizontalSizeClass == .regular
        #endif
    }
    
    /// Suppressed while the full editor is open so the badge and the form's
    /// segmented picker can't disagree about the draft value.
    private var levelChangeHandler: ((CDStudent.Level) -> Void)? {
        isEditing ? nil : { level in changeLevel(to: level) }
    }

    /// Reassign the child's level straight from the header badge.
    private func changeLevel(to level: CDStudent.Level) {
        guard let studentID = student.id, level != student.level else { return }
        let repository = StudentRepository(context: viewContext, saveCoordinator: saveCoordinator)
        guard repository.updateStudent(id: studentID, level: level) else {
            logger.warning("Failed to change level: student \(studentID) not found")
            return
        }
        _ = repository.save(reason: "Change student level")
    }

    private func lessonName(for work: CDWorkModel) -> String {
        lessonsByID[uuidString: work.lessonID]?.name ?? "Lesson"
    }
    
    private func studentDisplay(for work: CDWorkModel) -> String {
        return student.shortName
    }
    
    private func needsAttention(for work: CDWorkModel) -> Bool {
        // Needs attention when the Attention list would hold it (a due date
        // nobody has looked at since, a check that has come, work gone quiet),
        // or the last note is 10+ days old. It used to flag any past due date,
        // which the check day was copied into (domain logic review 2026-11-20, R4).
        if LessonsAndWorkTriage.bucket(for: work, context: viewContext) == .attention { return true }
        if let lastNoteDate = latestNoteDate(for: work) {
            return daysSince(lastNoteDate) >= 10
        }
        // Use cached value to avoid repeated database queries during rendering
        let workID = work.id ?? UUID()
        let schoolDaysSinceCreated = cachedAgeSchoolDays[workID] ?? 0
        return schoolDaysSinceCreated >= 10
    }

    private func latestNoteDate(for work: CDWorkModel) -> Date? {
        let notes = (work.unifiedNotes?.allObjects as? [CDNote]) ?? []
        return notes.compactMap { note in
            let updated = note.updatedAt ?? .distantPast
            let created = note.createdAt ?? .distantPast
            return max(updated, created)
        }.max()
    }

    private func daysSince(_ date: Date) -> Int {
        // Clamped to the school-year counter epoch (see `SchoolYearCounters`).
        let start = AppCalendar.startOfDay(SchoolYearCounters.countFrom(date))
        let now = AppCalendar.startOfDay(Date())
        let comps = AppCalendar.shared.dateComponents([.day], from: start, to: now)
        return comps.day ?? 0
    }

    private func ageSchoolDays(for work: CDWorkModel) -> Int {
        // Use cached value to avoid repeated database queries during rendering
        return cachedAgeSchoolDays[work.id ?? UUID()] ?? 0
    }

    /// Logs a status from a card's menu. `WorkLogService` leaves the failure
    /// message to its callers, and this one dropped it, so a failed save
    /// looked like nothing happened (bug hunt 2026-10-12 #55).
    private func logWork(_ rows: [CDWorkModel], as status: WorkStatus) {
        let entries = rows.map { WorkLogService.Entry(work: $0, status: status) }
        do {
            try WorkLogService.log(entries, context: viewContext, saveCoordinator: saveCoordinator)
        } catch {
            ToastService.shared.showError(
                PresentationFailureMessage.message(for: error, fallback: "Couldn't log that work. Try again.")
            )
            return
        }
        // Re-fetch from the source of truth: the "Working on" fetch
        // excludes closed work, so a just-closed card drops out.
        onWorkChanged()
    }

    var body: some View {
        VStack(spacing: 0) {
            StudentHeaderView(
                student: student,
                layout: isRegularWidth ? .leading : .centered,
                onChangeLevel: levelChangeHandler
            )
                .padding(.top, isRegularWidth ? 12 : 36)
                .padding(.bottom, isRegularWidth ? 20 : 0)
            if isEditing {
                StudentEditForm(
                    draftFirstName: $draftFirstName,
                    draftLastName: $draftLastName,
                    draftNickname: $draftNickname,
                    draftBirthday: $draftBirthday,
                    draftBornAfterSunset: $draftBornAfterSunset,
                    hasDraftBirthday: hasDraftBirthday,
                    draftLevel: $draftLevel,
                    draftStartDate: $draftStartDate,
                    draftEnrollmentStatus: $draftEnrollmentStatus,
                    draftDateWithdrawn: $draftDateWithdrawn
                )
            } else {
                if !student.isEnrolled {
                    DepartureBanner(status: student.enrollmentStatus, dateDeparted: student.dateDeparted)
                }
                StudentInfoRows(student: student, useGrid: isRegularWidth)
                
                Divider()
                    .padding(.top, AppTheme.Spacing.small)

                // Working on section
                VStack(alignment: .leading, spacing: AppTheme.Spacing.small) {
                    Text("Working on")
                        .font(.headline)
                        .padding(.horizontal, AppTheme.Spacing.xsmall)
                    if workCache.isEmpty {
                        Text("No active work.")
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, AppTheme.Spacing.small)
                            .padding(.vertical, AppTheme.Spacing.compact)
                    } else {
                        ForEach(workCache, id: \.objectID) { work in
                            WorkCard.grid(
                                work: work,
                                lessonTitle: lessonName(for: work),
                                studentDisplay: studentDisplay(for: work),
                                needsAttention: needsAttention(for: work),
                                ageSchoolDays: ageSchoolDays(for: work),
                                onOpen: { w in
                                    selectedWorkID = w.id ?? UUID()
                                },
                                onLog: { rows, status in
                                    logWork(rows, as: status)
                                },
                                onSchedule: { w, day in
                                    // The Work grid's own write: the earliest
                                    // still-scheduled check-in moves to the day
                                    // (or one is made).
                                    WorkCheckInService(context: viewContext).scheduleCheck(for: w, on: day)
                                    if saveCoordinator.save(viewContext, reason: "Schedule work check") {
                                        // Re-fetch so the card's parent-computed attention state
                                        // recomputes deterministically.
                                        onWorkChanged()
                                    }
                                }
                            )
                            .padding(.vertical, AppTheme.Spacing.xsmall)
                            .padding(.horizontal, AppTheme.Spacing.xsmall)
                        }
                    }
                }
                .padding(.vertical, AppTheme.Spacing.small)

                Divider()
                    .padding(.top, AppTheme.Spacing.small)

                StudentWatchingSection(student: student)

                Divider()
                    .padding(.top, AppTheme.Spacing.small)

                // Shown only when a to-do shared with Tide names her.
                StudentTideTodosSection(student: student)

                NextLessonsSection(upNext: upNext, snapshots: nextLessonsForStudent, lessonsByID: lessonsByID)

                Divider()
                    .padding(.top, AppTheme.Spacing.small)

                GuardianListSection(student: student)
            }
        }
        // Cap content width so labels and values don't drift apart on wide windows.
        .frame(maxWidth: 960)
        .frame(maxWidth: .infinity)
        .task(id: workCache.map(\.objectID)) {
            await precomputeAgeValues()
        }
    }
    
    // MARK: - Performance Optimization
    
    /// Precompute age values once for all work items to avoid repeated database queries during rendering
    private func precomputeAgeValues() async {
        let cache = SchoolCalendarService.shared
        let today = Date()
        
        guard !workCache.isEmpty else {
            cachedAgeSchoolDays = [:]
            return
        }
        
        // Find date range for all work items
        let allDates = workCache.map { work in
            WorkNeglect.lastMeaningfulTouchDate(
                for: work,
                checkIns: (work.checkIns?.allObjects as? [CDWorkCheckIn]),
                notes: (work.unifiedNotes?.allObjects as? [CDNote])
            )
        }
        
        guard let minDate = allDates.min(), allDates.max() != nil else { return }
        
        // Preload school days cache for entire range
        cache.preloadNonSchoolDays(from: minDate, to: today, using: viewContext)
        
        // Compute all age values using cached data
        var result: [UUID: Int] = [:]
        for work in workCache {
            let lastTouch = WorkNeglect.lastMeaningfulTouchDate(
                for: work,
                checkIns: (work.checkIns?.allObjects as? [CDWorkCheckIn]),
                notes: (work.unifiedNotes?.allObjects as? [CDNote])
            )
            let age = cache.schoolDaysSinceCreation(
                createdAt: lastTouch, asOf: today, using: viewContext
            )
            if let workID = work.id { result[workID] = age }
        }
        
        cachedAgeSchoolDays = result
    }
}
