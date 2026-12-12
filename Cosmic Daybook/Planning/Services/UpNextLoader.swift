//
//  UpNextLoader.swift
//  Cosmic Daybook
//
//  Reads the notebook into an `UpNextInput` for the Up next trial: the upper
//  elementary roster, the five subjects' strands in library order (less the
//  lessons marked Not a lesson), the record, the plans on the calendar, who
//  is absent or with a co-teacher, the school calendar, and the trial's own
//  marks from `UpNextLedger`. It writes nothing.
//
//  A child's current strand in a subject is Danny's pick when he has made
//  one; otherwise the strand of her latest lesson in it this school year, if
//  that strand still has lessons left. History is never inferred: it is a
//  Biology or Geography strand only when he picks it.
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

    /// How many weekdays after today the preview shows.
    static let previewWeekdays = 4

    func load(today date: Date = Date(), settings: UpNextSettings = UpNextSettingsStore.current) -> Loaded {
        let today = calendar.startOfDay(for: date)
        let isSchoolDay = SchoolDayChecker.isSchoolDay(today, using: context)
        let past = schoolDays(before: today, count: max(settings.windowDays - 1, 4))
        let previewDays = weekdays(after: today, count: Self.previewWeekdays).map { day in
            (day: day, isSchoolDay: SchoolDayChecker.isSchoolDay(day, using: context))
        }
        let upcoming = previewDays.filter(\.isSchoolDay).map(\.day)

        let students = DataQueryService(context: context).fetchAllStudents(excludeWithdrawn: true)
        let children = students.filter { $0.level == .upper }
        let childIDs = children.compactMap { $0.id?.uuidString }
        let adolescentIDs = Set(students.filter { $0.level == .adolescent }.compactMap { $0.id?.uuidString })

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
            roster: (line: Set(childIDs), adolescents: adolescentIDs)
        )

        var input = UpNextInput(
            today: today,
            pastSchoolDays: past,
            upcomingSchoolDays: upcoming,
            children: children.compactMap { student in
                student.id.map { UpNextChild(id: $0.uuidString, name: student.shortName) }
            }.sorted { $0.name < $1.name },
            lessons: library.lessons,
            strandLessons: library.strandLessons,
            currentStrands: currentStrands(children: childIDs, library: library, given: given, today: today),
            given: given
        )
        library.fillPickAStrand(&input)
        input.plans = calendarPlans.plans
        input.unrecordedPlans = calendarPlans.unrecorded
        input.ready = readyLessons(library: library, roster: Set(childIDs))
        input.wholeClassStrands = wholeClassStrands(library: library)
        input.otherLessons = calendarPlans.otherLessons
        applyMarks(to: &input, children: childIDs)
        input.settings = settings
        let away = fillAway(&input, from: today, through: last)
        return Loaded(
            input: input, previewDays: previewDays, isSchoolDay: isSchoolDay, plansByID: calendarPlans.objectIDs,
            awayToday: away[calendar.startOfDay(for: today)] ?? .empty
        )
    }

    /// The trial's own marks from the ledger.
    private func applyMarks(to input: inout UpNextInput, children childIDs: [String]) {
        let today = input.today
        let ledger = ledger.withRecords(in: context)
        input.notToday = ledger.notToday(on: today)
        input.resting = ledger.resting(on: today)
        input.notReady = Dictionary(uniqueKeysWithValues: childIDs.map { ($0, ledger.notReady(for: $0)) })
        input.heldSince = ledger.heldSince
        input.postponed = ledger.postponed
        input.todayWritten = ledger.written(on: today) != nil && !ledger.topUpRequested(on: today)
        if ledger.topUpRequested(on: today) {
            // A child taken off today's lesson stays off today's line.
            let takenOff = input.notReady.filter { $0.value.values.contains { $0.contains(today) } }.keys
            input.notToday.formUnion(takenOff)
        }
    }

    // MARK: - Plans on the calendar

    struct CalendarPlans {
        var plans: [UpNextPlan] = []
        var unrecorded: [UpNextPlan] = []
        var otherLessons: [Date: Int] = [:]
        var objectIDs: [String: NSManagedObjectID] = [:]
    }

    /// The line's open plans from `first` through `last` (today's that Up next
    /// wrote are not targets; earlier ones Danny answered "not given" drop
    /// out), and the adolescent lessons each day that count toward the limit.
    func readPlans(
        from first: Date, through last: Date, today: Date, library: Library,
        roster: (line: Set<String>, adolescents: Set<String>)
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
            if ours.isEmpty {
                if children.contains(where: roster.adolescents.contains) { result.otherLessons[day, default: 0] += 1 }
                continue
            }
            guard !assignment.isGiven, library.lessons[assignment.lessonID] != nil else { continue }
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

    /// The lessons in the five subjects' areas and History, in sequence order.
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
                // Her latest lesson in the subject this year, History aside.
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

    /// Absences, early pickups and co-teacher groups from Schedules. A half
    /// the guide has a turn in is away for everyone. Returns the days read.
    @discardableResult
    func fillAway(_ input: inout UpNextInput, from first: Date, through last: Date) -> [Date: AwayDay] {
        let days = AwayTimes.days(from: first, through: last, in: context, calendar: calendar)
        let children = input.children.map(\.id)
        for (day, away) in days {
            var absent = Set<String>()
            var halves: [UpNextHalf: Set<String>] = [:]
            for clash in away.away(children: children) where clash.block.reason == .absent {
                absent.formUnion(clash.studentIDs)
            }
            for child in children where !absent.contains(child.uppercased()) {
                let free = Set(away.freeHalves(children: [child]))
                if !free.contains(.morning) { halves[.morning, default: []].insert(child) }
                if !free.contains(.afternoon) { halves[.afternoon, default: []].insert(child) }
            }
            let key = calendar.startOfDay(for: day)
            let byID = Dictionary(uniqueKeysWithValues: children.map { ($0.uppercased(), $0) })
            input.absent[key] = Set(absent.compactMap { byID[$0] })
            input.away[key] = halves
        }
        return days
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
