// ReadyForTomorrow+Loading.swift
// Reads "Ready for <day>" from the notebook (plan "Ready for tomorrow").
//
// Which lessons: Up next's running list for that date when it has any (its
// picks for days ahead are read, never written, so some have no plan on the
// calendar yet), joined with every plan on the calendar that day the list
// doesn't already hold; with Up next off, the calendar's plans alone. One
// list, so the count, the day, the shelf and the prints agree.
//
// Times: the running list's estimates, else the time the guide set. Clashes
// come from the calendar's plans only (the running list already steps every
// estimate past blocks and groups): Up next's day check (`UpNextDayCheck`)
// on that day's Schedules, plus a set time inside one of the class's blocks.

import CoreData
import Foundation

@MainActor
extension ReadyForTomorrow {

    /// The next school day after `today`, read in full. `runningList` is
    /// Up next's list when the caller already has it (Today's model); nil
    /// reads one without the morning write.
    static func load(
        today: Date = Date(), runningList: UpNextRunningList? = nil, context: NSManagedObjectContext,
        calendar: Calendar = AppCalendar.shared
    ) -> ReadyForTomorrow {
        let day = calendar.startOfDay(for: NextDayPages.day(after: today, context: context))
        var ready = ReadyForTomorrow(day: day, dayName: dayName(day, today: today, calendar: calendar))
        let list = runningList ?? readOnlyRunningList(context: context)
        let plans = TodayDataFetcher.fetchLessons(
            day: day, nextDay: AppCalendar.dayStart(after: day), context: context
        ).filter { !$0.isDeleted && !$0.isGiven }
        let picked = pickedRows(
            list, on: day, calendar: calendar, leftFromEarlier: leftFromEarlier(list, before: day, context: context)
        )
        let lessonTable = SharedRecordReads.lessons(in: context)
        let lessonsByID = Dictionary(
            lessonTable.compactMap { lesson in lesson.id.map { ($0, lesson) } }, uniquingKeysWith: { first, _ in first }
        )
        let childIDs = Set(plans.flatMap(\.resolvedStudentIDs) + picked.flatMap { $0.children.compactMap(UUID.init) })
        let students = DataQueryService(context: context).fetchStudents(ids: childIDs)
        let names = Dictionary(
            students.compactMap { student in student.id.map { ($0, student.shortName) } },
            uniquingKeysWith: { first, _ in first }
        )
        let name: (UUID) -> String = { names[$0] ?? list.names[$0.uuidString.uppercased()] ?? "A child" }

        let raw = rawLessons(picked: picked, plans: plans, calendar: calendar)
        ready.lessons = raw.map { lesson(from: $0, lessonsByID: lessonsByID, table: lessonTable, name: name,
                                         context: context) }

        // The day as Schedules has it, with Up next's day times and rules.
        let ledger = (UpNextLedger.isSampleClass(context) ? UpNextLedger.sampleClass : .synced)
            .withRecords(in: context)
        let timing = UpNextTimingDays.days(from: day, count: 1, ledger: ledger, in: context, calendar: calendar).first
        let away = AwayTimes.days(from: day, through: day, in: context, calendar: calendar)[day] ?? .empty
        let keyNames = Dictionary(
            names.map { ($0.key.uuidString.uppercased(), $0.value) }, uniquingKeysWith: { first, _ in first }
        ).merging(list.names) { first, _ in first }
        if let timing {
            ready.blocks = blockLines(timing, names: keyNames)
        }
        ready.goodToKnow = goodToKnow(away: away, names: keyNames)
        ready.clashes = clashes(
            plans: plans, timing: timing, away: away, calendar: calendar,
            names: { keyNames[$0.uppercased()] ?? "A child" },
            lessonName: { displayName(lessonsByID[$0.resolvedLessonID], fallback: $0) }
        )
        ready.reminders = reminders(on: day, children: childIDs, context: context, calendar: calendar)
        ready.events = events(on: day, context: context, calendar: calendar)
        return ready
    }

    /// "Monday" for a day this week, else "Mon, Dec 21".
    static func dayName(_ day: Date, today: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: today), to: calendar.startOfDay(for: day)
        ).day ?? 0
        let style = dateStyle(calendar: calendar)
        return (1...6).contains(days)
            ? day.formatted(style.weekday(.wide))
            : day.formatted(style.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// Up next's running list as the app shows it, read without the morning
    /// write; on a day off it reads the next school day's plan. The Sample
    /// Class reads its own ledger, never My Class's.
    static func readOnlyRunningList(
        context: NSManagedObjectContext, previewWeekdays: Int = UpNextLoader.previewWeekdays
    ) -> UpNextRunningList {
        let model = UpNextTodayModel()
        model.previewWeekdays = previewWeekdays
        if UpNextLedger.isSampleClass(context) { model.useSampleClass() }
        model.writesPicks = false
        model.looksAheadOnDaysOff = true
        model.refresh(context: context)
        return UpNextRunningListBuilder.build(from: model, context: context)
    }

    /// The running list's rows on `day` (by date, never by index: on a day
    /// off the list starts at the next school day), not given, by time.
    /// Rows whose plan is in `leftFromEarlier` are left out: late in the day
    /// the list times today's open lessons onto the next day, but they are
    /// still today's plans, answered in the wrap-up's "still open".
    static func pickedRows(
        _ list: UpNextRunningList, on day: Date, calendar: Calendar, leftFromEarlier: Set<String> = []
    ) -> [UpNextRunningRow] {
        guard let index = list.days.firstIndex(where: { calendar.isDate($0.day, inSameDayAs: day) }) else { return [] }
        return list.rows(onDay: index).filter { row in
            !row.isGiven && !(row.planID.map { leftFromEarlier.contains($0.uppercased()) } ?? false)
        }
    }

    /// The upper-cased ids of the list's plans dated before `day` and not
    /// given (today's lessons still open, or older ones).
    static func leftFromEarlier(
        _ list: UpNextRunningList, before day: Date, context: NSManagedObjectContext
    ) -> Set<String> {
        let ids = Set(list.rows.compactMap { $0.planID.flatMap(UUID.init(uuidString:)) })
        guard !ids.isEmpty else { return [] }
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(format: "id IN %@ AND scheduledFor != nil AND scheduledFor < %@",
                                        Array(ids), day as NSDate)
        return Set(context.safeFetch(request).filter { !$0.isDeleted && !$0.isGiven }
            .compactMap { $0.id?.uuidString.uppercased() })
    }

    // MARK: - One lesson

    /// The picked rows, then the calendar's plans the list doesn't hold.
    static func rawLessons(
        picked: [UpNextRunningRow], plans: [CDLessonAssignment], calendar: Calendar
    ) -> [RawLesson] {
        var raw: [RawLesson] = []
        var planIDsShown = Set<String>()
        for row in picked {
            let plan = row.planID.flatMap { planID in
                plans.first { $0.id?.uuidString.uppercased() == planID.uppercased() }
            }
            if let planID = row.planID { planIDsShown.insert(planID.uppercased()) }
            raw.append(RawLesson(
                id: row.id, lessonID: UUID(uuidString: row.lessonID), fallbackName: row.lessonName,
                children: row.children.compactMap(UUID.init), start: row.timed.start, isEstimate: row.timed.isEstimate,
                plan: plan
            ))
        }
        for plan in plans where !planIDsShown.contains(plan.id?.uuidString.uppercased() ?? "") {
            raw.append(RawLesson(
                id: plan.id?.uuidString ?? UUID().uuidString, lessonID: plan.resolvedLessonID,
                fallbackName: plan.lessonTitleSnapshot ?? "A lesson", children: plan.resolvedStudentIDs,
                start: plan.setTimeMinute(using: calendar), isEstimate: false, plan: plan
            ))
        }
        return raw
    }

    struct RawLesson {
        let id: String
        let lessonID: UUID?
        let fallbackName: String
        let children: [UUID]
        let start: Int?
        let isEstimate: Bool
        let plan: CDLessonAssignment?
    }

    private static func displayName(_ lesson: CDLesson?, fallback plan: CDLessonAssignment) -> String {
        guard let lesson else { return plan.lessonTitleSnapshot ?? "A lesson" }
        let nickname = (lesson.nickname ?? "").trimmed()
        return nickname.isEmpty ? lesson.name : nickname
    }

    private static func lesson(
        from raw: RawLesson, lessonsByID: [UUID: CDLesson], table: [CDLesson], name: (UUID) -> String,
        context: NSManagedObjectContext
    ) -> Lesson {
        let record = raw.lessonID.flatMap { lessonsByID[$0] }
        let nickname = (record?.nickname ?? "").trimmed()
        let fullName = record?.name ?? raw.fallbackName
        let practice = (record?.practiceLine ?? "").trimmed()
        var lesson = Lesson(
            id: raw.id, lessonID: raw.lessonID, name: nickname.isEmpty ? fullName : nickname, fullName: fullName,
            childIDs: raw.children,
            childNames: PresentationSessionSummary.list(raw.children.map(name).sorted()),
            start: raw.start, isEstimate: raw.isEstimate, planObjectID: raw.plan?.objectID,
            hasPages: record.map { LessonPlanDocument.attachment(for: $0) != nil } ?? false,
            materials: record?.materialsItems ?? [], practiceLine: practice.isEmpty ? nil : practice
        )
        if let record, !raw.children.isEmpty {
            let check = LessonReadyCheck.load(
                lesson: record, childIDs: raw.children, names: name, lessons: table, context: context
            )
            let ids = Dictionary(
                raw.children.map { ($0.uuidString.uppercased(), $0) }, uniquingKeysWith: { first, _ in first }
            )
            let readiness = readiness(check, ids: ids)
            lesson.readyLine = readiness.line
            lesson.notReady = readiness.notReady
            lesson.openWork = readiness.openWork
        }
        return lesson
    }

    // MARK: - Clashes

    // swiftlint:disable:next function_parameter_count
    private static func clashes(
        plans: [CDLessonAssignment], timing: UpNextTimingDay?, away: AwayDay, calendar: Calendar,
        names: (String) -> String, lessonName: (CDLessonAssignment) -> String
    ) -> [Clash] {
        var result: [Clash] = []
        let checked = plans.map { plan in
            let start = plan.setTimeMinute(using: calendar)
            return (plan, UpNextDayCheck.Lesson(
                name: lessonName(plan), children: AwayDay.keys(plan.resolvedStudentIDs),
                start: start, half: start.map { ScheduleDayHalf(minute: $0) }
            ))
        }
        // Up next's day check: its double-booked lines come first and name
        // two lessons, so they have no one plan to move. Its away lines come
        // last, lesson by lesson, so the check run on each plan alone gives
        // that plan's lines (never matched by name: two plans can share one).
        let own = checked.map { plan, lesson in
            (plan, UpNextDayCheck.lines(lessons: [lesson], notFitting: 0, away: away, name: names))
        }
        let all = UpNextDayCheck.lines(lessons: checked.map(\.1), notFitting: 0, away: away, name: names)
        let awayCount = own.reduce(0) { $0 + $1.1.count }
        result += all.prefix(max(all.count - awayCount, 0)).map { Clash(text: $0, plan: nil) }
        for (plan, lines) in own {
            result += lines.map { Clash(text: $0, plan: plan.objectID) }
        }
        if let timing {
            result += blockClashes(
                lessons: checked.map { TimedLesson(name: $0.1.name, start: $0.1.start, plan: $0.0.objectID) },
                blocks: timing.classBlocks
            )
        }
        return result
    }

    // MARK: - Good to know and reminders

    /// "Absent: Ora K", the day's known absences (late arrivals and early
    /// pickups show as blocks on the day).
    private static func goodToKnow(away: AwayDay, names: [String: String]) -> [String] {
        let absent = Set(away.blocks.filter { $0.reason == .absent }.flatMap(\.studentIDs))
            .map { names[$0.uppercased()] ?? "A child" }.sorted()
        return absent.isEmpty ? [] : ["Absent: \(PresentationSessionSummary.list(absent))"]
    }

    /// To-dos due or set for the day, overdue ones naming a child on the
    /// day's lessons, the day note and booked meetings.
    private static func reminders(
        on day: Date, children: Set<UUID>, context: NSManagedObjectContext, calendar: Calendar
    ) -> [String] {
        let next = AppCalendar.dayStart(after: day)
        var lines: [String] = []
        let request = CDFetchRequest(CDTodoItem.self)
        request.predicate = NSPredicate(
            format: "isCompleted == NO AND isSomeday == NO AND ((dueDate != nil AND dueDate < %@) "
                + "OR (scheduledDate != nil AND scheduledDate < %@))",
            next as NSDate, next as NSDate
        )
        for todo in context.safeFetch(request) where !todo.isDeleted {
            let dates = [todo.dueDate, todo.scheduledDate].compactMap { $0 }
            let date = dates.max() ?? day
            let isOnDay = dates.contains { calendar.isDate($0, inSameDayAs: day) }
            let namesAChild = !children.isDisjoint(with: todo.resolvedStudentIDs)
            let title = todo.title.trimmed()
            guard !title.isEmpty else { continue }
            if isOnDay {
                lines.append("To do: \(title)")
            } else if namesAChild, date < day {
                lines.append("Overdue: \(title)")
            }
        }
        let note = TodayDataFetcher.padText(day: day, context: context).trimmed()
        if !note.isEmpty {
            let first = note.split(whereSeparator: \.isNewline).prefix(3).joined(separator: " · ")
            lines.append("Day note: \(first)")
        }
        let meetings = TodayDataFetcher.fetchScheduledMeetings(day: day, nextDay: next, context: context).meetings
        if !meetings.isEmpty {
            let ids = Set(meetings.flatMap { $0.allStudentIDs.compactMap(UUID.init(uuidString:)) })
            let who = DataQueryService(context: context).fetchStudents(ids: ids).map(\.shortName).sorted()
            lines.append(who.isEmpty ? "A meeting is booked." : "Meeting with \(PresentationSessionSummary.list(who))")
        }
        return lines
    }

    /// The day's calendar events, one line each.
    private static func events(on day: Date, context: NSManagedObjectContext, calendar: Calendar) -> [String] {
        let next = AppCalendar.dayStart(after: day)
        var lines: [String] = []
        for event in TodayDataFetcher.fetchCalendarEvents(day: day, nextDay: next, context: context)
        where !event.isDeleted {
            lines.append(eventLine(title: event.title, start: event.startDate, isAllDay: event.isAllDay,
                                   calendar: calendar))
        }
        return lines
    }
}
