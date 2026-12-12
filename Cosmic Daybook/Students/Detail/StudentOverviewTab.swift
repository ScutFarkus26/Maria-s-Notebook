// StudentOverviewTab.swift
// The Overview tab of a child's page (students essentials 2026-12-03, item 16),
// top to bottom: her last lesson and her next one; the last lesson in each
// area; what she is working on and what is being watched; her latest
// observation and this month's attendance; and, folded away, About her.
// Everything it says comes in as `StudentOverviewSummary`, so it draws in one
// pass (and in a picture).

import OSLog
import SwiftUI
import CoreData

nonisolated private let logger = Logger.students

struct StudentOverviewTab: View {
    let student: CDStudent
    let summary: StudentOverviewSummary
    @Binding var workCache: [CDWorkModel]
    @Binding var selectedWorkID: UUID?
    /// Her lessons by id, for the work cards' lesson names.
    let lessonsByID: [UUID: CDLesson]
    /// Re-fetches the parent's authoritative work cache after a work mutation, so the
    /// "Working on" list reflects status/due-date changes immediately (the fetch excludes
    /// completed work and recomputes attention state).
    let onWorkChanged: () -> Void
    /// Takes her off today's Up next pick; nil where it can't (no pick today, the Sample Class).
    let onNotReady: (() -> Void)?
    /// Meet now on the Meetings card.
    var onMeetNow: () -> Void = {}
    /// About opens folded; the pictures open it.
    var isAboutExpanded = false

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    @State private var cachedAgeSchoolDays: [UUID: Int] = [:]

    /// Wide panes (macOS / iPad regular) put the cards in pairs; a phone stacks them.
    private var isRegularWidth: Bool {
        #if os(macOS)
        true
        #else
        horizontalSizeClass == .regular
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !student.isEnrolled {
                DepartureBanner(status: student.enrollmentStatus, dateDeparted: student.dateDeparted)
            }
            pair(lastLessonCard, upNextCard)
            StudentMeetingsCard(student: student, onMeetNow: onMeetNow)
            areaStrip
            pair(workingOnCard, watchingCard)
            // Shown only when a to-do shared with Tide names her.
            StudentTideTodosSection(student: student)
            pair(observationCard, attendanceCard)
            StudentAboutSection(student: student, isExpanded: isAboutExpanded)
        }
        .padding(.top, 16)
        // Cap content width so labels and values don't drift apart on wide windows.
        .frame(maxWidth: 960)
        .frame(maxWidth: .infinity)
        .task(id: workCache.map(\.objectID)) {
            await precomputeAgeValues()
        }
    }

    @ViewBuilder
    private func pair(_ leading: some View, _ trailing: some View) -> some View {
        if isRegularWidth {
            HStack(alignment: .top, spacing: 16) {
                leading.frame(maxHeight: .infinity, alignment: .top)
                trailing.frame(maxHeight: .infinity, alignment: .top)
            }
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.overviewCardFillsHeight, true)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                leading
                trailing
            }
        }
    }

    // MARK: - Last lesson and Up next

    private var lastLessonCard: some View {
        OverviewCard(title: "Last lesson") {
            if let last = summary.lastLesson {
                Text(last.lessonName)
                    .font(.headline)
                Text(lastLessonLine(last))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Text("No lessons given in the last year.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// "Math · yesterday · with Ben R, Hana K and Kai L · Given".
    private func lastLessonLine(_ last: StudentOverviewSummary.LastLesson) -> String {
        var parts: [String] = []
        if !last.area.isEmpty { parts.append(last.area) }
        parts.append(StudentOverviewWords.day(last.date))
        if !last.classmates.isEmpty { parts.append("with " + StudentOverviewWords.list(last.classmates)) }
        parts.append(last.standing)
        return parts.joined(separator: " · ")
    }

    private var upNextCard: some View {
        OverviewCard(title: "Up next") {
            if let next = summary.upNext {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(next.lessonName)
                            .font(.headline)
                        Text(upNextLine(next))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    if next.isTodaysPick, let onNotReady {
                        Button("Not ready", action: onNotReady)
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help("Take her off this lesson today; she is first in line for it next time")
                    }
                }
            } else {
                Text("Nothing planned yet.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// "Biology · today, 10:15 · small group of 4".
    private func upNextLine(_ next: StudentOverviewSummary.UpNextLesson) -> String {
        var parts: [String] = []
        if !next.subject.isEmpty { parts.append(next.subject) }
        if let day = next.day {
            var when = StudentOverviewWords.day(day)
            if let time = next.time { when += ", " + time.formatted(date: .omitted, time: .shortened) }
            parts.append(when)
        } else {
            parts.append("not on a day yet")
        }
        if let size = next.groupSize { parts.append(StudentOverviewWords.group(size)) }
        return parts.joined(separator: " · ")
    }

    // MARK: - Last lesson in each area

    private var areaStrip: some View {
        OverviewCard(title: "Last lesson in each area") {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 120), spacing: 10, alignment: .topLeading)],
                alignment: .leading,
                spacing: 10
            ) {
                ForEach(summary.areas) { tile in
                    AreaTileView(tile: tile)
                }
            }
        }
    }

    // MARK: - Working on and Watching

    private var workingOnCard: some View {
        OverviewCard(title: "Working on") {
            if workCache.isEmpty {
                Text("No open work.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(workCache, id: \.objectID) { work in
                    WorkCard.grid(
                        work: work,
                        lessonTitle: lessonName(for: work),
                        studentDisplay: student.shortName,
                        needsAttention: needsAttention(for: work),
                        ageSchoolDays: cachedAgeSchoolDays[work.id ?? UUID()] ?? 0,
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
                }
            }
        }
    }

    private var watchingCard: some View {
        OverviewCard(title: nil) {
            StudentWatchingSection(student: student)
        }
    }

    // MARK: - Latest observation and attendance

    private var observationCard: some View {
        OverviewCard(title: "Latest observation about \(student.firstName)") {
            if let observation = summary.observation {
                Text(observation.body)
                    .lineLimit(4)
                Text(observationLine(observation))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("No observations about \(student.firstName) in the last year.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// "Nov 27 · 6 days ago · 1 class note since (not shown here)".
    private func observationLine(_ observation: StudentOverviewSummary.Observation) -> String {
        var parts = [observation.date.formatted(.dateTime.month(.abbreviated).day())]
        let ago = StudentOverviewWords.day(observation.date)
        if ago != parts[0] { parts.append(ago) }
        if observation.classNotesSince > 0 {
            let noun = observation.classNotesSince == 1 ? "class note" : "class notes"
            parts.append("\(observation.classNotesSince) \(noun) since (not shown here)")
        }
        return parts.joined(separator: " · ")
    }

    private var attendanceCard: some View {
        OverviewCard(title: "Attendance this month") {
            if let attendance = summary.attendance, attendance.schoolDays > 0 {
                Text(attendance.line)
            } else {
                Text("No school days yet this month.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Work

private extension StudentOverviewTab {
    func lessonName(for work: CDWorkModel) -> String {
        lessonsByID[uuidString: work.lessonID]?.name ?? "Lesson"
    }

    func needsAttention(for work: CDWorkModel) -> Bool {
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

    func latestNoteDate(for work: CDWorkModel) -> Date? {
        let notes = (work.unifiedNotes?.allObjects as? [CDNote]) ?? []
        return notes.compactMap { note in
            let updated = note.updatedAt ?? .distantPast
            let created = note.createdAt ?? .distantPast
            return max(updated, created)
        }.max()
    }

    func daysSince(_ date: Date) -> Int {
        // Clamped to the school-year counter epoch (see `SchoolYearCounters`).
        let start = AppCalendar.startOfDay(SchoolYearCounters.countFrom(date))
        let now = AppCalendar.startOfDay(Date())
        let comps = AppCalendar.shared.dateComponents([.day], from: start, to: now)
        return comps.day ?? 0
    }

    /// Logs a status from a card's menu. `WorkLogService` leaves the failure
    /// message to its callers, and this one dropped it, so a failed save
    /// looked like nothing happened (bug hunt 2026-10-12 #55).
    func logWork(_ rows: [CDWorkModel], as status: WorkStatus) {
        let entries = rows.map { WorkLogService.Entry(work: $0, status: status) }
        do {
            try WorkLogService.log(entries, context: viewContext, saveCoordinator: saveCoordinator)
        } catch {
            logger.warning("Failed to log work from the student page: \(error)")
            ToastService.shared.showError(
                PresentationFailureMessage.message(for: error, fallback: "Couldn't log that work. Try again.")
            )
            return
        }
        // Re-fetch from the source of truth: the "Working on" fetch
        // excludes closed work, so a just-closed card drops out.
        onWorkChanged()
    }

    /// Precompute age values once for all work items to avoid repeated database queries during rendering
    func precomputeAgeValues() async {
        let cache = SchoolCalendarService.shared
        let today = Date()
        guard !workCache.isEmpty else {
            cachedAgeSchoolDays = [:]
            return
        }
        let touches = workCache.map { work in
            (work, WorkNeglect.lastMeaningfulTouchDate(
                for: work,
                checkIns: (work.checkIns?.allObjects as? [CDWorkCheckIn]),
                notes: (work.unifiedNotes?.allObjects as? [CDNote])
            ))
        }
        guard let minDate = touches.map(\.1).min() else { return }
        // Preload school days cache for entire range
        cache.preloadNonSchoolDays(from: minDate, to: today, using: viewContext)
        var result: [UUID: Int] = [:]
        for (work, lastTouch) in touches {
            if let workID = work.id {
                result[workID] = cache.schoolDaysSinceCreation(createdAt: lastTouch, asOf: today, using: viewContext)
            }
        }
        cachedAgeSchoolDays = result
    }
}
