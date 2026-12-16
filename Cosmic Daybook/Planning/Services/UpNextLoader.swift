//
//  UpNextLoader.swift
//  Cosmic Daybook
//
//  Reads the notebook into an `UpNextInput` for the Up next trial: the upper
//  elementary roster and, while the Merged classes add-on is on, the other
//  class (its subjects, only in the teacher's times with them, with the
//  lessons already planned for them), the six subjects' strands in library order (less the
//  lessons marked Not a lesson), the record, the plans on the calendar, who
//  is absent or with a co-teacher, the school calendar, and the trial's own
//  marks from `UpNextLedger`. It writes nothing.
//
//  A child's current strand in a subject is Danny's pick when he has made
//  one; otherwise the strand of her latest lesson in it this school year, if
//  that strand still has lessons left. History is a subject of its own
//  since 2026-12-11.
//

import CoreData
import Foundation

@MainActor
struct UpNextLoader {

    /// What the view needs besides the engine's input.
    struct Loaded {
        var input: UpNextInput
        /// The weekdays after today the preview covers, with whether school is on.
        var previewDays: [(day: Date, isSchoolDay: Bool)]
        /// Whether today is a school day; when not, nothing is planned or written.
        var isSchoolDay: Bool
        /// The plans on the calendar the engine read, by id, for the card's buttons.
        var plansByID: [String: NSManagedObjectID]
        /// Today's busy picture from Schedules, for the day check
        /// (`UpNextDayCheck`): co-teacher groups, early pickups, absences.
        var awayToday: AwayDay = .empty
    }

    let context: NSManagedObjectContext
    var ledger: UpNextLedger = .synced
    var calendar: Calendar = AppCalendar.shared
    /// How many weekdays after today this load previews: the line's own few,
    /// or more for What comes next's proposed day (`LessonWhatsNext`).
    var previewWeekdays: Int = UpNextLoader.previewWeekdays

    /// How many weekdays after today the preview shows.
    static let previewWeekdays = 4

    /// `settings` nil reads the day's own (`UpNextSettingsStore.settings(for:)`);
    /// `mergedClasses` nil reads the add-on from the ledger's store.
    func load(
        today date: Date = Date(), settings: UpNextSettings? = nil, mergedClasses: MergedClassesResolved? = nil
    ) -> Loaded {
        let today = calendar.startOfDay(for: date)
        let settings = settings ?? UpNextSettingsStore.settings(for: today, calendar: calendar)
        let addOn = mergedClasses
            ?? MergedClassesAddOn.resolved(in: context, store: ledger.addOnStore, today: today, calendar: calendar)
        let isSchoolDay = SchoolDayChecker.isSchoolDay(today, using: context)
        let past = schoolDays(before: today, count: UpNextPlanner.gridDays - 1)
        let previewDays = previewWindow(after: today).map { day in
            (day: day, isSchoolDay: SchoolDayChecker.isSchoolDay(day, using: context))
        }
        let upcoming = previewDays.filter(\.isSchoolDay).map(\.day)

        let students = DataQueryService(context: context).fetchAllStudents(excludeWithdrawn: true)
        // The upper children, then the other class while the Merged classes add-on is on.
        let otherLevel = addOn.settings.level
        let others = addOn.isOn ? students.filter { $0.level == otherLevel } : []
        let children = students.filter { $0.level == .upper } + others
        let childIDs = children.compactMap { $0.id?.uuidString }
        let adolescentIDs = Set(others.compactMap { $0.id?.uuidString })

        let library = lineLibrary()
        // The shared whole-record read: kept until the record changes.
        let index = SharedRecordReads.recordIndex(in: context)
        var given: [String: [String: [Date]]] = [:]
        for child in childIDs {
            for (lessonID, detail) in index.givenByStudent[child] ?? [:] where library.lessons[lessonID] != nil {
                given[child, default: [:]][lessonID] = detail.days.map { calendar.startOfDay(for: $0) }
            }
        }

        let first = past.first ?? today
        let last = upcoming.last ?? today
        let calendarPlans = readPlans(
            from: first, through: last, today: today, library: library,
            roster: (line: Set(childIDs), adolescents: adolescentIDs),
            joiners: addOn.isOn ? addOn.settings.joinsSometimes : []
        )

        var input = UpNextInput(
            today: today,
            pastSchoolDays: past,
            upcomingSchoolDays: upcoming,
            children: Self.lineChildren(children, otherLevel: otherLevel),
            lessons: library.lessons,
            strandLessons: library.strandLessons,
            currentStrands: currentStrands(children: childIDs, library: library, given: given, today: today),
            given: given
        )
        library.fillPickAStrand(&input)
        input.plans = calendarPlans.plans
        input.plannedLater = plannedAfter(last, roster: Set(childIDs))
        input.unrecordedPlans = calendarPlans.unrecorded
        input.ready = readyLessons(library: library, roster: Set(childIDs))
        input.wholeClassStrands = wholeClassStrands(library: library)
        input.otherLessons = calendarPlans.otherLessons
        input.otherClassPlans = calendarPlans.otherClassPlans
        input.otherClassLessonNames = calendarPlans.otherClassLessonNames
        applyMarks(to: &input, children: childIDs)
        input.stalePractice = settings.practiceFirst
            ? stalePractice(children: Set(childIDs), library: library, today: today, days: settings.practiceStaleDays)
            : [:]
        input.settings = settings
        let away = fillAway(&input, from: today, through: last)
        if addOn.isOn {
            input.otherClass = otherClass(
                addOn.settings, days: [today] + upcoming, away: away, weeklyTurns: addOn.weeklyTurns
            )
            // Their plans on a day with no time with them stay where the
            // calendar has them: not timed, and not counted in another day's time.
            let windowDays = input.otherClass?.capacity ?? [:]
            input.otherClassPlans.removeAll { windowDays[$0.day] == nil }
        }
        // Exceptions beat Schedules' days (Settings › Up next › Exceptions).
        UpNextException.apply(ledger.withRecords(in: context).exceptions, to: &input, calendar: calendar)
        return Loaded(
            input: input, previewDays: previewDays, isSchoolDay: isSchoolDay, plansByID: calendarPlans.objectIDs,
            awayToday: away[calendar.startOfDay(for: today)] ?? .empty
        )
    }

    /// child → lessons on the line with practice still open that nobody has
    /// checked since it was given, or not in `days` days (How it plans, step
    /// 3). The special cases' daily pass asks it too (`UpNextExceptionEnds`).
    func stalePractice(
        children: Set<String>, library: Library, today: Date, days: Int
    ) -> [String: Set<String>] {
        guard !children.isEmpty else { return [:] }
        let lessonIDs = Dictionary(
            library.lessons.keys.map { ($0.uppercased(), $0) }, uniquingKeysWith: { first, _ in first }
        )
        let request = CDFetchRequest(CDWorkModel.self)
        request.predicate = WorkStatus.openPredicate
        request.relationshipKeyPathsForPrefetching = ["participants"]
        let staleBefore = calendar.date(byAdding: .day, value: -days, to: today) ?? today
        let wanted = Dictionary(children.map { ($0.uppercased(), $0) }, uniquingKeysWith: { first, _ in first })
        var result: [String: Set<String>] = [:]
        for work in context.safeFetch(request) where !work.isDeleted && work.status.isOpen {
            guard let lessonID = lessonIDs[work.lessonID.uppercased()] else { continue }
            let made = work.createdAt ?? work.assignedAt ?? .distantPast
            let touched = work.lastTouchedAt.flatMap { $0 > made.addingTimeInterval(60) ? $0 : nil }
            guard touched.map({ $0 < staleBefore }) ?? true else { continue }
            for child in WorkGrouping.studentIDs(of: work) {
                guard let id = wanted[child.uuidString.uppercased()] else { continue }
                result[id, default: []].insert(lessonID)
            }
        }
        return result
    }

    /// The trial's own marks from the ledger.
    private func applyMarks(to input: inout UpNextInput, children childIDs: [String]) {
        let today = input.today
        let ledger = ledger.withRecords(in: context)
        input.notToday = ledger.notToday(on: today)
        input.resting = ledger.resting(on: today)
        input.notReady = Dictionary(uniqueKeysWithValues: childIDs.map { ($0, ledger.notReady(for: $0)) })
        let flags = ledger.presentAgain()
        input.presentAgain = flags.filter { childIDs.contains($0.key) }
        input.pairs = ledger.pairs
        input.heldSince = ledger.heldSince
        input.postponed = ledger.postponed
        input.todayWritten = ledger.written(on: today) != nil && !ledger.topUpRequested(on: today)
        if ledger.topUpRequested(on: today) {
            // A child taken off today's lesson stays off today's line.
            let takenOff = input.notReady.filter { $0.value.values.contains { $0.contains(today) } }.keys
            input.notToday.formUnion(takenOff)
            // So does a child whose lesson today was answered Not given.
            let sentBack = ledger.sentBack(on: today)
            input.notToday.formUnion(childIDs.filter { sentBack.contains($0.uppercased()) })
        }
    }

    // MARK: - Plans on the calendar

    struct CalendarPlans {
        var plans: [UpNextPlan] = []
        var unrecorded: [UpNextPlan] = []
        var otherLessons: [Date: Int] = [:]
        var otherClassPlans: [UpNextPlan] = []
        var otherClassLessonNames: [String: String] = [:]
        var objectIDs: [String: NSManagedObjectID] = [:]
    }

    /// The line's open plans from `first` through `last` (today's that Up next
    /// wrote are not targets; earlier ones Danny answered "not given" drop
    /// out), and the other class's plans outside the line's library (none
    /// while the Merged classes add-on is off), with any joiners on them.
    func readPlans(
        from first: Date, through last: Date, today: Date, library: Library,
        roster: (line: Set<String>, adolescents: Set<String>), joiners: Set<String> = []
    ) -> CalendarPlans {
        let ledger = ledger.withRecords(in: context)
        let written = ledger.written(on: today)
        let countsAs = ledger.countsAs
        let notGiven = ledger.notGivenPlans
        var result = CalendarPlans()
        for assignment in plannedAssignments(from: first, through: last) {
            guard let id = assignment.id?.uuidString, let when = assignment.scheduledFor else { continue }
            let day = calendar.startOfDay(for: when)
            let children = assignment.studentIDs
            let ours = children.filter(roster.line.contains)
            guard !ours.isEmpty, !assignment.isGiven else { continue }
            guard library.lessons[assignment.lessonID] != nil else {
                // Counted for Today's summary; from today on, timed into their time.
                guard children.contains(where: roster.adolescents.contains) else { continue }
                result.otherLessons[day, default: 0] += 1
                if day >= today {
                    let theirs = ours.filter { roster.adolescents.contains($0) || joiners.contains($0.uppercased()) }
                    result.otherClassPlans.append(UpNextPlan(
                        id: id, lessonID: assignment.lessonID, day: day, children: theirs.sorted()
                    ))
                    result.objectIDs[id] = assignment.objectID
                    result.otherClassLessonNames[assignment.lessonID] = lessonName(assignment.lessonID)
                }
                continue
            }
            var plan = UpNextPlan(id: id, lessonID: assignment.lessonID, day: day, children: ours.sorted())
            plan.half = DayPeriod(scheduledFor: when, using: calendar) == .morning ? .morning : .afternoon
            plan.isTarget = !(day == today && written?.contains(id) == true)
            plan.countsAs = countsAs[id]
            result.objectIDs[id] = assignment.objectID
            if day < today {
                if !notGiven.contains(id) { result.unrecorded.append(plan) }
            } else {
                result.plans.append(plan)
            }
        }
        return result
    }

    // MARK: - Marked ready

    /// child → lessons marked ready for her: plans in the Inbox (open, with
    /// no day) of a lesson in the line. "Mark ready" makes one; scheduling
    /// or giving it takes it out.
    func readyLessons(library: Library, roster: Set<String>) -> [String: Set<String>] {
        var ready: [String: Set<String>] = [:]
        for draft in inboxPlans() where library.lessons[draft.lessonID] != nil {
            for child in draft.studentIDs where roster.contains(child) {
                ready[child, default: []].insert(draft.lessonID)
            }
        }
        return ready
    }

    /// Open plans with no day (the Inbox).
    /// child → lessons on her open plans dated after `last` (whole days).
    func plannedAfter(_ last: Date, roster: Set<String>) -> [String: Set<String>] {
        guard let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: last)) else { return [:] }
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(
            format: "scheduledFor >= %@ AND stateRaw != %@", end as NSDate, LessonAssignmentState.presented.rawValue
        )
        var result: [String: Set<String>] = [:]
        for plan in context.safeFetch(request) where !plan.isDeleted && !plan.isGiven {
            for child in plan.studentIDs where roster.contains(child) {
                result[child, default: []].insert(plan.lessonID)
            }
        }
        return result
    }

    func inboxPlans() -> [CDLessonAssignment] {
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(
            format: "scheduledFor == nil AND stateRaw != %@", LessonAssignmentState.presented.rawValue
        )
        return context.safeFetch(request).filter { !$0.isDeleted && !$0.isGiven }
    }

    // MARK: - The library

    struct Library {
        var lessons: [String: UpNextLesson] = [:]
        var strandLessons: [UpNextStrand: [String]] = [:]
        /// subject → the strands it may draw from, by area then name.
        var strandsBySubject: [UpNextSubject: [UpNextStrand]] = [:]
        /// lesson → its prerequisites that are in the library too.
        var prerequisites: [String: [String]] = [:]
        /// Each strand's place in its area, in album order, for Pick a
        /// strand (`UpNextLoader+AlbumOrder`).
        var strandOrder: [UpNextStrand: Int] = [:]
    }

    /// The lessons in the six subjects' areas, in sequence order.
    func lineLibrary() -> Library {
        let all = SharedRecordReads.lessons(in: context)
        // Notes for the guide (`isTeacherNote`) never reach `order`; the
        // ledger's Not a lesson marks still count until the launch pass has
        // turned them into the flag. Its Big group OK marks are no longer read:
        // a strand's Whole class for now switch took their place.
        let order = LessonSequenceOrder(lessons: all)
        let skipped = ledger.withRecords(in: context).notALessons
        var library = Library()
        let areas = Set(UpNextSubject.allCases.flatMap(\.areas).map { $0.lowercased() })
        for subArea in order.subAreas where areas.contains(subArea.area.lowercased()) {
            let strand = UpNextStrand(area: subArea.area, sequence: subArea.sequence)
            let ids = order.lessonIDs(area: subArea.area, sequence: subArea.sequence).filter { !skipped.contains($0) }
            guard !ids.isEmpty else { continue }
            library.strandLessons[strand] = ids
            for id in ids {
                library.lessons[id] = UpNextLesson(
                    id: id, name: order.position(of: id)?.name ?? "", strand: strand
                )
            }
            for subject in UpNextSubject.allCases
            where subject.areas.contains(where: { $0.caseInsensitiveCompare(subArea.area) == .orderedSame }) {
                library.strandsBySubject[subject, default: []].append(strand)
            }
        }
        for lesson in all {
            guard let id = lesson.id?.uuidString, library.lessons[id] != nil else { continue }
            let listed = lesson.prerequisiteLessonUUIDs.map(\.uuidString)
                .filter { $0 != id && library.lessons[$0] != nil }
            if !listed.isEmpty { library.prerequisites[id] = listed }
        }
        library.strandOrder = strandOrder(library, lessons: all)
        return library
    }

    // MARK: - Strands

    func currentStrands(
        children: [String], library: Library, given: [String: [String: [Date]]], today: Date
    ) -> [String: [UpNextSubject: [UpNextStrand]]] {
        let yearStart = Self.schoolYearStart(containing: today, calendar: calendar)
        let ledger = ledger.withRecords(in: context)
        var result: [String: [UpNextSubject: [UpNextStrand]]] = [:]
        for child in children {
            let picks = ledger.strandPicks(for: child) { library.strandLessons[$0] != nil }
            let had = Set((given[child] ?? [:]).keys)
            for subject in UpNextSubject.allCases {
                if let picked = picks[subject] {
                    result[child, default: [:]][subject] = picked
                    continue
                }
                // Her latest lesson in the subject this year.
                let latest = (given[child] ?? [:]).compactMap { lessonID, days -> (UpNextStrand, Date)? in
                    guard let lesson = library.lessons[lessonID], lesson.subject == subject,
                          let day = days.max(), day >= yearStart else { return nil }
                    return (lesson.strand, day)
                }.max { $0.1 < $1.1 }
                guard let strand = latest?.0,
                      (library.strandLessons[strand] ?? []).contains(where: { !had.contains($0) }) else { continue }
                result[child, default: [:]][subject] = [strand]
            }
        }
        return result
    }

    static func schoolYearStart(containing day: Date, calendar: Calendar) -> Date {
        let defaults = UserDefaults.standard
        let month = defaults.integer(forKey: UserDefaultsKeys.schoolYearStartMonth)
        let dayOfMonth = defaults.integer(forKey: UserDefaultsKeys.schoolYearStartDay)
        return SchoolYear.containing(
            day, startMonth: month == 0 ? 9 : month, startDay: dayOfMonth == 0 ? 1 : dayOfMonth, calendar: calendar
        ).start
    }

    // MARK: - Days

    func schoolDays(before day: Date, count: Int) -> [Date] {
        var result: [Date] = []
        var cursor = day
        var tries = 0
        while result.count < count, tries < 120 {
            cursor = calendar.date(byAdding: .day, value: -1, to: cursor) ?? cursor
            if SchoolDayChecker.isSchoolDay(cursor, using: context) { result.append(cursor) }
            tries += 1
        }
        return result.reversed()
    }

    /// The weekdays the line previews after `today`. When every one of them
    /// is a day off (the last day before a break), the window starts again
    /// at the first school day back, so Ready and the day-ahead preview show
    /// that day's lessons rather than none (bug hunt 2026-12-15).
    func previewWindow(after today: Date) -> [Date] {
        let window = weekdays(after: today, count: previewWeekdays)
        guard !window.contains(where: { SchoolDayChecker.isSchoolDay($0, using: context) }),
              let last = window.last else { return window }
        var cursor = last
        for _ in 0..<120 {
            cursor = calendar.date(byAdding: .day, value: 1, to: cursor) ?? cursor
            guard SchoolDayChecker.isSchoolDay(cursor, using: context) else { continue }
            let dayBefore = calendar.date(byAdding: .day, value: -1, to: cursor) ?? cursor
            return weekdays(after: dayBefore, count: previewWeekdays)
        }
        return window
    }

    func weekdays(after day: Date, count: Int) -> [Date] {
        var result: [Date] = []
        var cursor = day
        while result.count < count {
            cursor = calendar.date(byAdding: .day, value: 1, to: cursor) ?? cursor
            if !calendar.isDateInWeekend(cursor) { result.append(calendar.startOfDay(for: cursor)) }
        }
        return result
    }

    // MARK: - The calendar and Schedules

    /// Planned and given presentations dated from `first` through `last`.
    func plannedAssignments(from first: Date, through last: Date) -> [CDLessonAssignment] {
        guard let end = calendar.date(byAdding: .day, value: 1, to: last) else { return [] }
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(
            format: "scheduledFor >= %@ AND scheduledFor < %@", first as NSDate, end as NSDate
        )
        request.sortDescriptors = [NSSortDescriptor(keyPath: \CDLessonAssignment.scheduledFor, ascending: true)]
        return context.safeFetch(request).filter { !$0.isDeleted }
    }

}

// MARK: - Whole class for now

extension UpNextLoader {
    /// The line's strands switched to "Whole class for now"
    /// (`CDStrand.wholeClassForNow`), spelled as the library files them. A
    /// strand with twins (one name in one area under two ids, before the
    /// duplicate cleanup folds them) is on while any twin is, as the fold
    /// keeps it; the switch turns every twin off together
    /// (`StrandService.setWholeClassForNow`).
    func wholeClassStrands(library: Library) -> Set<UpNextStrand> {
        let request = CDFetchRequest(CDStrand.self)
        request.predicate = NSPredicate(format: "wholeClassForNow == YES")
        let switched = Set(context.safeFetch(request).filter { !$0.isDeleted }.map {
            UpNextStrand(area: $0.area, sequence: $0.name)
        })
        return Set(library.strandLessons.keys.filter(switched.contains))
    }
}
