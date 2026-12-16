//
//  UpNextTimingDays.swift
//  Cosmic Daybook
//
//  The days the timing rule reads (plan "Up next running list", step 2):
//  each school day as Schedules resolves it, so cancels, Only This Day
//  changes, one-offs, Out Today and no-school days all count, plus the day's
//  start and clean-up from Up next's ledger. `day(from:)` is plain; only
//  `days(_:)` reads the store.
//

import CoreData
import Foundation

nonisolated enum UpNextTimingDays {

    /// The Merged classes add-on as the timing day reads it: its settings,
    /// the other class's children, and the guide's weekly turns.
    nonisolated struct OtherClass: Sendable {
        var settings: MergedClassesSettings
        var children: Set<String>
        var weeklyTurns: [MergedClassesLegacy.Turn] = []
    }

    /// One resolved day as the timing rule reads it:
    /// - the class's own blocks: a room's blocks (not the adolescent room's)
    ///   that nobody teaches and that name no children, as lunch, recess,
    ///   quiet time and specials are kept in "Our class";
    /// - the guide's turns in a room, and whether he is out (`AwayTimes.day`);
    ///   a turn in the adolescent room is their lesson time (`lessonWindows`),
    ///   not a stretch he is away;
    /// - the children away for a stretch (a co-teacher's group, leaving early)
    ///   and those absent all day.
    /// `adolescentIDs` are whom the guide's turn in the adolescent room is for.
    /// With `otherClass` (the Merged classes add-on on), the teacher's times
    /// with the other class are the windows, theirs alone
    /// (`otherClassOnlyInWindows`); a turn that holds their lessons and
    /// overlaps one isn't counted twice, and one that doesn't is a stretch
    /// the guide is away.
    static func day(
        from resolved: ScheduleDay, times: UpNextLedger.DayTimes, adolescentIDs: Set<String> = [],
        otherClass: OtherClass? = nil,
        calendar: Calendar = AppCalendar.shared
    ) -> UpNextTimingDay {
        let away = AwayTimes.day(from: resolved, adolescentIDs: adolescentIDs)
        var timing = UpNextTimingDay(day: resolved.day, start: times.start, cleanUp: times.cleanUp)
        timing.classBlocks = classBlocks(resolved)
        if let otherClass {
            let children = Set(otherClass.children.map { $0.uppercased() })
            let windows = MergedClassesWindows.windows(
                on: resolved.day, settings: otherClass.settings, turns: away.turns,
                weeklyTurns: otherClass.weeklyTurns, calendar: calendar
            )
            timing.otherClassChildren = children
            timing.otherClassOnlyInWindows = true
            timing.lessonWindows = windows.map {
                UpNextBusy(start: $0.start, end: $0.end, title: $0.title, children: children)
            }
            for turn in away.turns where !windows.contains(where: {
                turn.holdsAdolescentLessons && $0.start < turn.endMinute && turn.startMinute < $0.end
            }) {
                let title = turn.roomName.isEmpty ? "your turn" : turn.roomName
                timing.guideBusy.append(UpNextBusy(start: turn.startMinute, end: turn.endMinute, title: title))
            }
        }
        for turn in away.turns where otherClass == nil {
            let busy = UpNextBusy(
                start: turn.startMinute, end: turn.endMinute, title: turn.roomName.isEmpty ? "your turn" : turn.roomName
            )
            if turn.holdsAdolescentLessons, !away.adolescentIDs.isEmpty {
                // The adolescents' lesson time: theirs first, the rest free.
                // With nobody it's for (the Merged classes add-on off), it is
                // a stretch the guide is away like any other turn.
                timing.lessonWindows.append(UpNextBusy(
                    start: busy.start, end: busy.end, title: busy.title, children: away.adolescentIDs
                ))
            } else {
                timing.guideBusy.append(busy)
            }
        }
        timing.guideIsOut = away.guideIsOut
        for block in away.blocks {
            let children = Set(block.studentIDs.map { $0.uppercased() })
            switch block.reason {
            case .absent:
                timing.absent.formUnion(children)
            case .leavingEarly:
                timing.childrenBusy.append(UpNextBusy(
                    start: block.startMinute, end: block.endMinute, title: "leaving early", children: children
                ))
            case .group:
                let title = block.title.isEmpty ? "\(block.personName)'s group" : block.title
                timing.childrenBusy.append(UpNextBusy(
                    start: block.startMinute, end: block.endMinute, title: title, children: children
                ))
            }
        }
        return timing
    }

    /// The class's own blocks on the day: lunch, recess, quiet time, specials.
    static func classBlocks(_ resolved: ScheduleDay) -> [UpNextBusy] {
        resolved.lanes
            .filter { $0.lane.kind == .room && !ScheduleDayResolver.isAdolescentRoom($0.lane) }
            .flatMap(\.items)
            .compactMap { item -> UpNextBusy? in
                guard case .block(let block) = item.kind, block.teacherLaneID == nil,
                      block.values.studentIDs.isEmpty, block.values.lengthMinutes > 0 else { return nil }
                let title = block.values.title.trimmingCharacters(in: .whitespacesAndNewlines)
                return UpNextBusy(
                    start: block.values.startMinute, end: block.values.endMinute,
                    title: title.isEmpty ? "a class block" : title
                )
            }
            .sorted { ($0.start, $0.end) < ($1.start, $1.end) }
    }

    /// The school days from `first` on, at most `count` of them, looking no
    /// further than `searchDays` days ahead, each ready for the timing rule.
    /// Each day comes with `withRules` already applied (the ledger's special
    /// cases), before held meetings are placed.
    /// `meetingsFrom`: on today, the minute an overdue child's meeting may
    /// start from at the earliest (a lesson under way ends), past now.
    /// The Merged classes add-on is read from the ledger's store
    /// (`UpNextLedger.addOnStore`) unless `mergedClasses` is passed; off, the
    /// other class has no window and nothing of theirs is timed.
    @MainActor
    static func days(
        from first: Date, count: Int, searchDays: Int = 21,
        ledger: UpNextLedger, in context: NSManagedObjectContext, calendar: Calendar = AppCalendar.shared,
        meetingsFrom: Int? = nil,
        mergedClasses: MergedClassesResolved? = nil
    ) -> [UpNextTimingDay] {
        let start = calendar.startOfDay(for: first)
        guard count > 0, let last = calendar.date(byAdding: .day, value: searchDays, to: start) else { return [] }
        let nonSchool = SchoolDayChecker.nonSchoolDaySet(
            in: start..<TimetableService.dayAfter(last, calendar: calendar), using: context, calendar: calendar
        )
        var schoolDays: [Date] = []
        var cursor = start
        while cursor <= last, schoolDays.count < count {
            if !nonSchool.contains(cursor) { schoolDays.append(cursor) }
            cursor = TimetableService.dayAfter(cursor, calendar: calendar)
        }
        guard let lastSchoolDay = schoolDays.last else { return [] }
        let timetable = TimetableService.timetable(from: start, through: lastSchoolDay, in: context, calendar: calendar)
        let childrenAway = ScheduleChildrenAway.days(
            from: start, through: lastSchoolDay, in: context, calendar: calendar
        )
        let addOn = mergedClasses
            ?? MergedClassesAddOn.resolved(in: context, store: ledger.addOnStore, today: start, calendar: calendar)
        let otherLevel = addOn.settings.level
        let adolescentIDs = addOn.isOn
            ? Set(ScheduleLessonPlan.studentLevels(in: context).filter { $0.value == otherLevel }.keys)
            : []
        let otherClass: OtherClass? =
            addOn.isOn
            ? OtherClass(settings: addOn.settings, children: adolescentIDs, weeklyTurns: addOn.weeklyTurns) : nil
        // The booked meetings that hold time: pinned ones and overdue
        // children's (plan "Meetings at times").
        let meetings = MeetingRequests.load(
            from: start, through: lastSchoolDay, in: context, calendar: calendar
        )
        // A held meeting with no free time left on its day is the first of the next.
        var carried: [MeetingRequest] = []
        let exceptions = ledger.exceptions
        return schoolDays.map { day in
            let resolved = ScheduleDayResolver.resolve(ScheduleDayResolver.Input(
                day: day, lanes: timetable.lanes, blocks: timetable.blocks, changes: timetable.changes,
                isSchoolDay: true, childrenAway: childrenAway[day] ?? [], calendar: calendar
            ))
            // How it plans' rules and the special cases first, so a held
            // meeting never lands in time a child isn't available.
            let timing = withRules(
                Self.day(from: resolved, times: ledger.dayTimes(on: day), adolescentIDs: adolescentIDs,
                    otherClass: otherClass, calendar: calendar
                ),
                exceptions: exceptions, calendar: calendar
            )
            let from = MeetingTime.nowMinute(on: day, calendar: calendar)
                .map { ledger.earliestMinute(max($0, meetingsFrom ?? $0), on: day) }
            let held = meetings.holding(on: timing, from: from, carried: carried, calendar: calendar)
            carried = held.leftOver
            return held.day
        }
    }
}

extension UpNextTimingDays {

    /// The day with How it plans' half-day rule and the exceptions that hold
    /// on it: one lesson a child in each half or not, who may have two in a
    /// half, and who isn't available (plan "Up next rules in Settings"; not
    /// on with no subject counts too, plan "Up next in three layers").
    @MainActor
    static func withRules(
        _ day: UpNextTimingDay, exceptions: [UpNextException], calendar: Calendar
    ) -> UpNextTimingDay {
        var day = day
        day.onePerHalf = UpNextSettingsStore.settings(for: day.day, calendar: calendar).onePerHalf
        for half in ScheduleDayHalf.allCases {
            let allowed = UpNextException.mayDoubleUp(exceptions, on: day.day, in: half, calendar: calendar)
            if !allowed.isEmpty { day.mayDoubleUp[half] = allowed }
        }
        let notOn = UpNextException.inForce(
            exceptions.filter { $0.kind == .notOn && $0.subject == nil }, on: day.day, calendar: calendar
        )
        for exception in exceptions.filter({ $0.kind == .unavailable && $0.holds(on: day.day, calendar: calendar) })
            + notOn {
            let children = Set(exception.children.map { $0.uppercased() })
            switch exception.part.half {
            case nil:
                day.absent.formUnion(children)
            case .morning?:
                day.childrenBusy.append(UpNextBusy(
                    start: 0, end: ScheduleDayHalf.noon, title: "not available", children: children
                ))
            case .afternoon?:
                day.childrenBusy.append(UpNextBusy(
                    start: ScheduleDayHalf.noon, end: 24 * 60, title: "not available", children: children
                ))
            }
        }
        return day
    }

    /// What the special cases ask of Up next's pick on each of `days`
    /// (`UpNextTimingItem.limits`): the half it may be given in, or not that
    /// day. Only in and not on in its subject, for any of its children, the
    /// newer winning a clash child by child (`inForce`, as the planner reads
    /// them): one overruled for the pick's children asks nothing of it.
    /// `names` (upper-cased id → name) words the quiet note. None for
    /// Danny's own plans or a lesson given: special cases bind only Up
    /// next's own picks.
    nonisolated static func limits(
        for pick: UpNextPick, days: [UpNextTimingDay], exceptions: [UpNextException], names: [String: String],
        calendar: Calendar
    ) -> [Date: UpNextTimingLimit] {
        guard !pick.isTarget, !pick.isGiven else { return [:] }
        let children = Set(pick.children.map { $0.uppercased() })
        let isMine = { (exception: UpNextException) in
            exception.children.contains { children.contains($0.uppercased()) }
        }
        let mine = exceptions.filter { exception in
            (exception.kind == .onlyIn || exception.kind == .notOn) && exception.subject == pick.subject
                && isMine(exception)
        }
        guard !mine.isEmpty else { return [:] }
        let name = { (child: String) in names[child.uppercased()] ?? "A child" }
        var limits: [Date: UpNextTimingLimit] = [:]
        for day in days {
            var allowed = Set(ScheduleDayHalf.allCases)
            var words: String?
            // In force for the children the newer cases leave it, which may not be the pick's.
            for exception in UpNextException.inForce(mine, on: day.day, calendar: calendar) where isMine(exception) {
                let halves = exception.allowedHalves(on: day.day, calendar: calendar)
                guard halves.count < ScheduleDayHalf.allCases.count else { continue }
                allowed.formIntersection(halves)
                words = words ?? name(exception.children.first ?? "") + " " + exception.what(names: name)
            }
            guard let words, allowed.count < ScheduleDayHalf.allCases.count else { continue }
            limits[day.day] = UpNextTimingLimit(half: allowed.first, words: words)
        }
        return limits
    }
}
