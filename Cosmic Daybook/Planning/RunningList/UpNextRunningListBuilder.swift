// UpNextRunningListBuilder.swift
// The Up next page's list (plan "Up next running list", step 4): Up next's
// picks for today and the days ahead, in the saved order, each with its
// times from the timing rule and a quiet note saying why it moved. Worked
// out the same on every device from the same marks; nothing here is saved.

import CoreData
import Foundation

/// One lesson on the running list.
struct UpNextRunningRow: Identifiable, Hashable {
    let token: UpNextToken
    var id: String { token.text }
    let lessonID: String
    let lessonName: String
    /// Upper-cased child ids, sorted.
    let children: [String]
    /// "Maya S, Theo R".
    let childNames: String
    /// The plan on the calendar, when there is one (upper-cased).
    let planID: String?
    let isPinned: Bool
    /// For the whole class: not a child's lesson in its half (`UpNextTimingItem.isWholeClass`).
    var isWholeClass = false
    /// Minutes.
    let length: Int
    let timed: UpNextTimedItem
    /// "Check Naomi is ready for Long Division."
    var readyChecks: [String] = []
    /// "Naomi waited longest (4 days); …": why Up next picked it.
    var why: String?
    /// The special case (`UpNextException.id`) that moved her ahead, chose
    /// the lesson or placed it (`UpNextPick.specialCaseID`); its words end `why`.
    var specialCaseID: String?

    var isGiven: Bool {
        if case .given = timed.state { return true }
        return false
    }

    var isStarted: Bool {
        if case .started = timed.state { return true }
        return false
    }
}

/// The whole list, ready for the page and Today.
struct UpNextRunningList: Hashable {
    var rows: [UpNextRunningRow] = []
    var days: [UpNextTimingDay] = []
    /// The index in `rows` where "Today probably ends here" goes.
    var firstDayEndsBefore: Int?
    /// child id (upper-cased) → name.
    var names: [String: String] = [:]

    static let empty = UpNextRunningList()

    func rows(onDay index: Int) -> [UpNextRunningRow] {
        rows.filter { $0.timed.dayIndex == index }.sorted { $0.timed.start < $1.timed.start }
    }

    /// Today's lessons not given yet, then the next two after today ends (the
    /// "If there's time" extras), for Today.
    var todayOpen: [UpNextRunningRow] { rows(onDay: 0).filter { !$0.isGiven } }

    var extras: [UpNextRunningRow] {
        Array(rows.filter { ($0.timed.dayIndex ?? .max) > 0 && !$0.isGiven }.prefix(2))
    }
}

nonisolated enum UpNextRunningWords {

    /// "9:52"
    static func time(_ minute: Int) -> String {
        let hour = minute / 60
        let shown = hour > 12 ? hour - 12 : (hour == 0 ? 12 : hour)
        return String(format: "%d:%02d", shown, minute % 60)
    }

    /// "~9:52", or "9:52" once it is started or given.
    static func time(of item: UpNextTimedItem) -> String {
        (item.isEstimate ? "~" : "") + time(item.start)
    }

    /// "Today", "Tomorrow", "Monday".
    static func dayName(_ day: Date, today: Date, calendar: Calendar) -> String {
        if calendar.isDate(day, inSameDayAs: today) { return "Today" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: today)),
           calendar.isDate(day, inSameDayAs: tomorrow) { return "Tomorrow" }
        return day.formatted(.dateTime.weekday(.wide))
    }

    /// The quiet note under a row: why it isn't where it would have been.
    static func note(for item: UpNextTimedItem, names: [String: String], dayName: (Int) -> String) -> String? {
        if case .started(let minute) = item.state {
            return "Started \(time(minute)); everything after waits until it's given"
        }
        if let first = item.skipped.keys.min(), let why = item.skipped[first] {
            return reason(why, names: names) + ", so it moved to \(item.dayIndex.map(dayName) ?? "later")"
        }
        if let why = item.why, item.isEstimate { return reason(why, names: names) }
        if item.dayIndex == nil { return "Doesn't fit in the days ahead yet" }
        return nil
    }

    static func reason(_ why: UpNextTimedItem.Why, names: [String: String]) -> String {
        switch why {
        case .steppedPast(let title): "After \(title)"
        case .absent(let children):
            "\(PresentationSessionSummary.list(children.map { names[$0] ?? "A child" }.sorted())) absent"
        case .awayRestOfDay(let title): "\(title) runs to the end of the day"
        case .moved: "Moved at Start"
        case .noRoom: "No room before clean-up"
        case .movedUp(let title, let children):
            movedUp(title: title, who: children.map { names[$0] ?? "A child" }.sorted())
        case .twiceInHalf(let children, let half):
            "\(PresentationSessionSummary.list(children.map { names[$0] ?? "A child" }.sorted())) already "
                + "\(children.count == 1 ? "has" : "have") a lesson this \(half == .morning ? "morning" : "afternoon")"
        case .specialCase(let words): words
        case .waitsForOtherClassTime(let title): "Waits for your time \(title.lowercased())"
        }
    }

    /// "Moved up while Toba is at Kodesh", "Moved up while Toba and Rivka are away".
    static func movedUp(title: String, who: [String]) -> String {
        let place = title == "leaving early" ? "away" : "at \(title)"
        guard !who.isEmpty else { return "Moved up while the group is \(place)" }
        return "Moved up while \(PresentationSessionSummary.list(who)) \(who.count == 1 ? "is" : "are") \(place)"
    }
}

@MainActor
enum UpNextRunningListBuilder {

    /// One pick as the builder reads it.
    struct Pick: Hashable {
        var lessonID: String
        var lessonName: String
        var children: [String]
        /// "Maya S, Theo R".
        var childNames: String
        var planID: String?
        /// When it was given, for a lesson given today.
        var givenAt: Date?
        /// Up next's pick is a lesson already given (`UpNextPick.isGiven`).
        /// Without a `givenAt` today it takes no time and isn't on the list:
        /// before 2026-12-16 such a pick (given today with no plan of its
        /// own, so no time was found) was timed as an open lesson and held
        /// a slot today or on a later day.
        var isGiven = false
        /// "Check Naomi is ready for Long Division."
        var readyChecks: [String] = []
        var why: String?
        /// `UpNextPick.specialCaseID`.
        var specialCaseID: String?
        /// The special cases' limits on its days (`UpNextTimingDays.limits`);
        /// none for Danny's own plans. A pin overrides them.
        var limits: [Date: UpNextTimingLimit] = [:]
        /// The school day it was planned for (start of day), when known.
        var plannedDay: Date?
        /// The time Danny set on its plan, minutes after midnight: it is
        /// timed there, not wherever the list's order would put it.
        var setMinute: Int?
        /// For the whole class (`isWholeClass(_:line:)`).
        var isWholeClass = false
    }

    /// Whether a lesson for `children` is for the whole class: every child
    /// in `line` (upper-cased ids compared) is in it. Empty `line`: no.
    nonisolated static func isWholeClass(_ children: [String], line: [String]) -> Bool {
        guard !line.isEmpty else { return false }
        return Set(line.map { $0.uppercased() }).isSubset(of: Set(children.map { $0.uppercased() }))
    }

    /// The list from the picks in the engine's order (today's, then each day
    /// ahead), the ledger's marks, and the school days ahead.
    static func build(
        picks: [Pick], ledger: UpNextLedger, days: [UpNextTimingDay], now: Date, calendar: Calendar
    ) -> UpNextRunningList {
        var seen = Set<String>()
        let unique = picks.filter { pick in
            if pick.isGiven, !(pick.givenAt.map { calendar.isDate($0, inSameDayAs: now) } ?? false) {
                return false
            }
            let token = UpNextToken(planID: pick.planID, lessonID: pick.lessonID, children: pick.children)
            return seen.insert(token.text).inserted
        }
        let base = unique.map { UpNextToken(planID: $0.planID, lessonID: $0.lessonID, children: $0.children) }
        let order = UpNextListOrder.arrange(base: base, saved: ledger.listOrder)
        let pins = ledger.pins
        let started = ledger.started
        let moved = ledger.movedByDay
        let today = calendar.startOfDay(for: now)
        let lengths = ledger.lessonLengths
        let standardLength = ledger.standardLength
        // Done for the Morning: today is timed from noon (`morningOver`).
        let nowMinute = ledger.earliestMinute(
            calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now), on: today
        )
        let items: [UpNextTimingItem] = order.map { index in
            let pick = unique[index]
            let token = base[index]
            let length = lengths[pick.lessonID.uppercased()] ?? standardLength
            var state = UpNextTimingItem.State.open
            if let givenAt = pick.givenAt, calendar.isDate(givenAt, inSameDayAs: now) {
                let end = minute(of: givenAt, calendar: calendar)
                let begun = token.planID.flatMap { started[$0] }
                    .flatMap { calendar.isDate($0, inSameDayAs: now) ? minute(of: $0, calendar: calendar) : nil }
                state = .given(start: begun ?? max(end - length, 0), end: end)
            } else if let planID = token.planID, let begun = started[planID],
                      calendar.isDate(begun, inSameDayAs: now) {
                state = .started(minute: minute(of: begun, calendar: calendar))
            }
            let movedOff = Set(moved.compactMap { day, tokens in
                tokens.contains { $0.sameLesson(as: token) } ? day : nil
            })
            let isPinned = pins.contains { $0.sameLesson(as: token) }
            return UpNextTimingItem(
                id: token.text, children: Set(token.children), length: length, state: state, movedOff: movedOff,
                isPinned: isPinned, limits: isPinned ? [:] : pick.limits,
                plannedDay: pick.plannedDay.map { calendar.startOfDay(for: $0) },
                setMinute: pick.setMinute, isWholeClass: pick.isWholeClass
            )
        }
        let firstIsToday = days.first.map { calendar.isDate($0.day, inSameDayAs: today) } ?? false
        let timing = timeLeavingAnswersOut(
            items, hasPlan: order.map { unique[$0].planID != nil }, days: days,
            nowMinute: firstIsToday ? nowMinute : nil, today: today
        )
        let rows: [UpNextRunningRow] = order.enumerated().map { place, index in
            let pick = unique[index]
            let token = base[index]
            return UpNextRunningRow(
                token: token, lessonID: pick.lessonID, lessonName: pick.lessonName, children: token.children,
                childNames: pick.childNames,
                planID: token.planID, isPinned: pins.contains { $0.sameLesson(as: token) },
                isWholeClass: pick.isWholeClass,
                length: items[place].length, timed: timing.items[place], readyChecks: pick.readyChecks,
                why: pick.why, specialCaseID: pick.specialCaseID
            )
        }
        return UpNextRunningList(
            rows: rows, days: days, firstDayEndsBefore: firstIsToday ? timing.firstDayEndsBefore : nil
        )
    }

    /// The times, with one rule on top of `UpNextTiming`: once today's
    /// clean-up has passed, today's (and earlier days') open plans are waiting
    /// for an answer, given or Not given, so they take none of the days
    /// ahead's time. They come back untimed ("No room before clean-up"). Before
    /// this, "Ready for Tuesday" started late in the evening and its last
    /// lessons spilled to Wednesday.
    static func timeLeavingAnswersOut(
        _ items: [UpNextTimingItem], hasPlan: [Bool], days: [UpNextTimingDay], nowMinute: Int?, today: Date
    ) -> UpNextTiming.Result {
        let dayOver = nowMinute.flatMap { now in days.first.map { now >= $0.cleanUp } } ?? false
        let kept = items.indices.filter { place in
            guard dayOver, hasPlan[place], case .open = items[place].state,
                  let planned = items[place].plannedDay else { return true }
            return planned > today
        }
        guard kept.count < items.count else {
            return UpNextTiming.schedule(items, days: days, nowMinute: nowMinute)
        }
        let timing = UpNextTiming.schedule(kept.map { items[$0] }, days: days, nowMinute: nowMinute)
        var timed = items.map { UpNextTimedItem(id: $0.id, state: $0.state, why: .noRoom) }
        for (filtered, place) in kept.enumerated() { timed[place] = timing.items[filtered] }
        let ends = timing.firstDayEndsBefore.map { $0 < kept.count ? kept[$0] : items.count }
        return UpNextTiming.Result(items: timed, firstDayEndsBefore: ends)
    }

    static func minute(of date: Date, calendar: Calendar) -> Int {
        calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }
}

extension UpNextRunningListBuilder {

    /// The list for Up next's current reading: its picks, today's given times
    /// from the plans, and the next five school days from Schedules.
    @MainActor
    static func build(
        from model: UpNextTodayModel, context: NSManagedObjectContext, now: Date = Date(),
        calendar: Calendar = AppCalendar.shared
    ) -> UpNextRunningList {
        guard let result = model.result, let loaded = model.loaded else { return .empty }
        return build(reading: (result, loaded), ledger: model.ledger, context: context, now: now, calendar: calendar)
    }

    /// The same from a reading the model hasn't taken yet: the morning write
    /// asks it which of today's picks fit before clean-up.
    @MainActor
    static func build(
        reading: (result: UpNextResult, loaded: UpNextLoader.Loaded), ledger: UpNextLedger,
        context: NSManagedObjectContext, now: Date, calendar: Calendar
    ) -> UpNextRunningList {
        let (result, loaded) = reading
        let ledger = ledger.withRecords(in: context)
        let names = Dictionary(
            loaded.input.children.map { ($0.id.uppercased(), $0.name) }, uniquingKeysWith: { first, _ in first }
        )
        let exceptions = ledger.exceptions
        // The special cases' limits read the days before meetings are booked
        // in: they need only each day's halves and rules.
        // Today and the school days the preview plans (at least five).
        let dayCount = max(5, loaded.previewDays.count(where: \.isSchoolDay) + 1)
        let givenToday = givenTimes(on: now, in: context, calendar: calendar)
        let classLine = loaded.input.children.filter { !$0.isAdolescent }.map(\.id)
        let ruleDays = UpNextTimingDays.days(from: now, count: dayCount, ledger: ledger, in: context)
        let picks = ([result.today] + result.preview).flatMap { day in
            day.picks.map { (day: day.day, pick: $0) }
        }.map { planned in
            let pick = planned.pick
            let plan = pick.planID.flatMap { loaded.plansByID[$0] ?? loaded.plansByID[$0.uppercased()] }
                .flatMap { context.existing(CDLessonAssignment.self, $0) }
            let limits = UpNextTimingDays.limits(
                for: pick, days: ruleDays, exceptions: exceptions, names: names, calendar: calendar
            )
            return Pick(
                lessonID: pick.lessonID,
                lessonName: loaded.input.lessons[pick.lessonID]?.name ?? "A lesson",
                children: pick.children,
                childNames: pick.children.map { names[$0.uppercased()] ?? "A child" }.joined(separator: ", "),
                planID: pick.planID,
                givenAt: pick.isGiven
                    ? plan?.presentedAt ?? givenAt(pick.lessonID, children: pick.children, in: givenToday) : nil,
                isGiven: pick.isGiven,
                readyChecks: pick.readyChecks,
                why: pick.why,
                specialCaseID: pick.specialCaseID,
                limits: limits,
                plannedDay: planned.day,
                setMinute: pick.isGiven
                    ? nil : DayHalfPlanner.setMinute(of: plan?.scheduledFor, using: calendar),
                isWholeClass: pick.isWholeClass || isWholeClass(pick.children, line: classLine)
            )
        }
        let days = UpNextTimingDays.days(
            from: now, count: dayCount, ledger: ledger, in: context,
            meetingsFrom: underWayEnd(picks, ledger: ledger, now: now, calendar: calendar)
        )
        // The other class's own plans outside the line (Merged classes add-on):
        // timed into the teacher's time with them. Already on the calendar, so
        // nothing writes them.
        let theirs = loaded.input.otherClassPlans.map { plan in
            Pick(
                lessonID: plan.lessonID,
                lessonName: loaded.input.otherClassLessonNames[plan.lessonID] ?? "A lesson",
                children: plan.children,
                childNames: plan.children.map { names[$0.uppercased()] ?? "A child" }.joined(separator: ", "),
                planID: plan.id,
                plannedDay: plan.day
            )
        }
        var list = build(picks: picks + theirs, ledger: ledger, days: days, now: now, calendar: calendar)
        list.names = names.merging(groupNames(days, known: names, context: context)) { first, _ in first }
        return list
    }

    /// When each lesson given on `day` was given, by "LESSON|CHILD"
    /// (upper-cased ids): a given pick has no plan of its own to read it from.
    @MainActor
    static func givenTimes(on day: Date, in context: NSManagedObjectContext, calendar: Calendar) -> [String: Date] {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [:] }
        let request = CDFetchRequest(CDLessonPresentation.self)
        request.predicate = NSPredicate(
            format: "presentedAt >= %@ AND presentedAt < %@", start as NSDate, end as NSDate
        )
        var times: [String: Date] = [:]
        for row in context.safeFetch(request) {
            guard let at = row.presentedAt else { continue }
            let key = row.lessonID.uppercased() + "|" + row.studentID.uppercased()
            times[key] = max(times[key] ?? at, at)
        }
        return times
    }

    /// The latest time any of `children` was given `lessonID`, from `givenTimes`.
    static func givenAt(_ lessonID: String, children: [String], in times: [String: Date]) -> Date? {
        children.compactMap { times[lessonID.uppercased() + "|" + $0.uppercased()] }.max()
    }

    /// When the lessons started today and not yet given end (each runs its
    /// length, and on until now), so an overdue child's meeting waits for
    /// them; nil with none under way.
    static func underWayEnd(_ picks: [Pick], ledger: UpNextLedger, now: Date, calendar: Calendar) -> Int? {
        let started = ledger.started
        let nowMinute = minute(of: now, calendar: calendar)
        let ends = picks.compactMap { pick -> Int? in
            guard pick.givenAt == nil, let begun = pick.planID.flatMap({ started[$0.uppercased()] }),
                  calendar.isDate(begun, inSameDayAs: now) else { return nil }
            let length = ledger.lessonLengths[pick.lessonID.uppercased()] ?? ledger.standardLength
            return max(minute(of: begun, calendar: calendar) + length, nowMinute)
        }
        return ends.max()
    }

    /// The names of children in the days' groups (Kodesh, Book Club) who
    /// aren't on the line, such as adolescents, for the Calendar's groups lane.
    @MainActor
    private static func groupNames(
        _ days: [UpNextTimingDay], known: [String: String], context: NSManagedObjectContext
    ) -> [String: String] {
        let missing = Set(days.flatMap(\.childrenBusy).flatMap(\.children)).subtracting(known.keys)
        guard !missing.isEmpty else { return [:] }
        var found: [String: String] = [:]
        for student in DataQueryService(context: context).fetchAllStudents(excludeWithdrawn: false) {
            guard let id = student.id?.uuidString.uppercased(), missing.contains(id) else { continue }
            found[id] = student.shortName
        }
        return found
    }
}
