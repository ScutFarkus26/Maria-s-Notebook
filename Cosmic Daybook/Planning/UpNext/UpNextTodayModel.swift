//
//  UpNextTodayModel.swift
//  Cosmic Daybook
//
//  What Today's Up next section shows: the engine's plan for today and the
//  rest of the week, turned into picks for Today's lesson rows, notices
//  and preview tiles in plain words. On a school day's first look it writes
//  today's picks onto the calendar (`UpNextWriter`), once; after that it
//  only reads.
//
//  The buttons (Given, Not ready, Not today) are in +Actions.
//

import CoreData
import Foundation
import Observation

@Observable
@MainActor
final class UpNextTodayModel {

    /// One lesson card.
    struct Card: Identifiable, Hashable {
        let id: String
        let pick: UpNextPick
        let lessonName: String
        let children: [UpNextCardChild]
        /// The plan on the calendar the buttons act on.
        let planObjectID: NSManagedObjectID?
    }

    /// One tile of the rest of the week.
    struct PreviewTile: Identifiable, Hashable {
        let id: Date
        let title: String
        let detail: String
        let isSchoolDay: Bool
        /// How many lessons the preview plans that day (0 with no school).
        var lessonCount = 0
    }

    private(set) var cards: [Card] = []
    /// The cards by the plan on the calendar they stand for
    /// (`UpNextPick.planID`, a `CDLessonAssignment.id`), so Today's lesson
    /// rows can find their pick.
    private(set) var cardsByPlanID: [String: Card] = [:]
    private(set) var summary = ""
    /// "Biology has no strand for 17 children. …", one per subject.
    private(set) var noStrandLines: [String] = []
    private(set) var firstInLine = ""
    /// Children with no lesson that fits today (`missingOutLine`).
    private(set) var missingOut = ""
    private(set) var preview: [PreviewTile] = []
    /// Questions the engine raised (not ready twice, one-on-one).
    private(set) var flagItems: [UpNextFlagItem] = []
    /// The day check (`UpNextDayCheck`): over the limit, double-booked
    /// children, lessons that clash with Schedules. Set only by
    /// `updateDayCheck` (UpNextDayCheck.swift), from Today's reload.
    var dayCheckLines: [String] = []
    /// Lessons on today's calendar that the running list pushes past clean-up
    /// (`countNotFitting`), for the day check.
    var notFittingToday = 0
    /// Children Danny marked Not today, to undo.
    private(set) var notTodayChildren: [UpNextChild] = []
    /// Whether there is anything to show (a school day with an upper
    /// elementary roster).
    private(set) var isActive = false
    /// A plain sentence after a button, or a failure.
    var message: String?
    /// On iPhone and iPad before the Mac has added today's picks.
    private(set) var waitingOnMac: String?

    /// The running list from the last refresh, for Today's meeting times
    /// (plan "Meetings at times"); empty when Up next isn't active.
    @ObservationIgnored private(set) var lastRunningList = UpNextRunningList.empty
    private(set) var result: UpNextResult?
    private(set) var loaded: UpNextLoader.Loaded?
    private(set) var names: [String: String] = [:]
    private(set) var lessonNames: [String: String] = [:]

    @ObservationIgnored var ledger: UpNextLedger = .synced
    @ObservationIgnored var calendar: Calendar = AppCalendar.shared
    /// Whether this device adds picks to the calendar (the Mac only).
    @ObservationIgnored var writesPicks = UpNextWriter.writesOnThisDevice
    /// Whether a day off (a weekend, a holiday) shows the next school day's
    /// plan instead of nothing: the Up next page's list only, never Today.
    /// A day ahead is read, never written.
    @ObservationIgnored var looksAheadOnDaysOff = false
    /// The time now (tests set it).
    @ObservationIgnored var clock: () -> Date = { Date() }
    /// Weekdays after today the preview plans: the line's own few, or two
    /// weeks for Today's look at a day ahead (`TodayViewModel+DayAhead`).
    @ObservationIgnored var previewWeekdays = UpNextLoader.previewWeekdays
    /// The day off a look-ahead was read on, so a later `refresh` reads from
    /// it again rather than from the school day ahead (which would write).
    @ObservationIgnored private var readOnDayOff: Date?

    nonisolated static let waitingOnMacLine = "Today's picks are added on your Mac. Open Cosmic Daybook there."

    /// The Sample Class: a ledger of its own, never My Class's
    /// (`UpNextLedger+SampleClass`), and picks added on every device, since
    /// its store is local to each one.
    func useSampleClass() {
        ledger = .sampleClass
        writesPicks = true
    }

    // MARK: - Refresh

    /// What the line reads; a change to any of them redraws it.
    nonisolated static let inputEntities: Set<String> = [
        "LessonAssignment", "LessonPresentation", "Student", "Lesson", "AttendanceRecord",
        "NonSchoolDay", "SchoolDayOverride", "TimetableBlock", "TimetableChange", "WorkModel",
        // Up next's own marks, as records since schema 27 (`UpNextLedger+MarkRecords`).
        "UpNextMark",
        // Booked meetings: a pinned or held one takes time the lessons plan
        // around, and a held one met lets it go (plan "Meetings at times").
        "ScheduledMeeting", "StudentMeeting"
    ]

    @ObservationIgnored private(set) var changes: ManagedObjectChangeFlag?
    @ObservationIgnored private var refreshedDay: Date?
    /// Whether the first download from iCloud is still under way (the
    /// special cases' pass waits for it); tests answer for themselves.
    @ObservationIgnored var firstDownloadPending: () -> Bool = { FirstDownloadGate.isPending() }

    /// Today's reload: redraws only when `day` is today and something it
    /// reads changed (or the day turned). Any other day hides the section.
    /// On the device that adds the picks, the upkeep comes first (`keepUp`).
    func refreshIfNeeded(context: NSManagedObjectContext, day: Date, now: Date = Date()) {
        guard calendar.isDate(day, inSameDayAs: now) else {
            isActive = false
            return
        }
        if changes == nil {
            changes = ManagedObjectChangeFlag(entityNames: Self.inputEntities, context: context)
        }
        let changed = changes?.consume(pendingIn: context) ?? true
        let today = calendar.startOfDay(for: now)
        // An answer saved on the iPhone or iPad arrives as a top-up request.
        let topUp = writesPicks && ledger.topUpRequested(on: today)
        // How it plans' "Today" asked on another device: plan the rest of today again.
        let replan = writesPicks && ledger.withRecords(in: context).replanRequested(on: today)
        guard replan || changed || topUp || refreshedDay != today || !isActive else { return }
        refreshedDay = today
        keepUp(context: context, now: now)
        if replan {
            replanRestOfToday(context: context, now: now)
        } else {
            refresh(context: context, now: now)
        }
    }

    /// Reads the line for `now`'s day (by default the day it already shows),
    /// writes today's picks if they haven't been, and rebuilds everything
    /// shown. It changes no special case: a read-only look (Ready for
    /// tomorrow, a child's page, Claude's running list) only reads.
    func refresh(context: NSManagedObjectContext, now: Date? = nil) {
        // Never today's midnight: from it the whole day "fits" (a 9 PM top-up
        // wrote a full day of lessons onto 2026-12-15).
        let now = now ?? readOnDayOff ?? shownNow()
        let ledger = ledger.withRecords(in: context)
        var loader = UpNextLoader(context: context, ledger: ledger, calendar: calendar)
        loader.previewWeekdays = previewWeekdays
        var loaded = loader.load(today: now)
        readOnDayOff = nil
        if !loaded.isSchoolDay, looksAheadOnDaysOff, let ahead = nextSchoolDay(after: now, context: context) {
            loaded = loader.load(today: ahead)
            readOnDayOff = now
        }
        let isDayAhead = readOnDayOff != nil
        // Picks are added on the day itself, never from a day off.
        let writesPicks = writesPicks && !isDayAhead
        guard loaded.isSchoolDay, !loaded.input.children.isEmpty else {
            isActive = false
            lastRunningList = .empty
            cards = []
            cardsByPlanID = [:]
            dayCheckLines = []
            self.loaded = loaded
            result = nil
            return
        }
        let writer = UpNextWriter(context: context, ledger: ledger, calendar: calendar, writesPicks: writesPicks)
        // A device that doesn't write shows only what is on the calendar, so
        // no card stands for a plan that isn't there.
        // A day ahead is a preview on every device: the engine plans it in full.
        waitingOnMac = !isDayAhead && !writesPicks && ledger.written(on: loaded.input.today) == nil
            ? Self.waitingOnMacLine : nil
        if !writesPicks, !isDayAhead { loaded.input.todayWritten = true }
        var result = UpNextEngine.plan(loaded.input)
        if writer.needsWrite(loaded) {
            // The children due for a meeting are booked first, so an overdue
            // child's held time is in the list the picks are fitted to.
            let absent = UpNextTimingDays.days(from: now, count: 1, ledger: ledger, in: context, calendar: calendar)
                .first.map(\.absent) ?? []
            UpNextMeetingBooking.bookDue(today: now, absent: absent, in: context)
            // Today's picks are added from the list as it stands before the write.
            let fitting = fittingToday(runningList(result, loaded: loaded, context: context, now: now))
            if writer.writeToday(result, loaded: loaded, fits: { fitting.contains(Self.token($0)) }) != nil {
                loaded = loader.load(today: now)
                result = UpNextEngine.plan(loaded.input)
            }
        }
        if writesPicks { noteSwaps(loaded: loaded, ledger: ledger, context: context) }
        // One running list for the settled result serves both lines below.
        let list = runningList(result, loaded: loaded, context: context, now: now)
        lastRunningList = list
        notFittingToday = countNotFitting(result, list: list)
        names = Dictionary(loaded.input.children.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        missingOut = missingOutLine(result, loaded: loaded, list: list)
        self.loaded = loaded
        self.result = result
        names = Dictionary(loaded.input.children.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        lessonNames = loaded.input.lessons.mapValues(\.name)
        isActive = true
        rebuild(result: result, loaded: loaded, context: context)
    }

    /// The day the line shows, at the time now when that is today; the
    /// time now when it shows nothing yet.
    private func shownNow() -> Date {
        let clockNow = clock()
        guard let shown = loaded?.input.today else { return clockNow }
        return calendar.isDate(shown, inSameDayAs: clockNow) ? clockNow : shown
    }

    /// The first school day after `day`, within three weeks.
    private func nextSchoolDay(after day: Date, context: NSManagedObjectContext) -> Date? {
        var cursor = calendar.startOfDay(for: day)
        for _ in 0..<21 {
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { return nil }
            cursor = next
            if SchoolDayChecker.isSchoolDay(cursor, using: context) { return cursor }
        }
        return nil
    }

    private func rebuild(result: UpNextResult, loaded: UpNextLoader.Loaded, context: NSManagedObjectContext) {
        let input = loaded.input
        cards = makeCards(result.today.picks, loaded: loaded, context: context)
        cardsByPlanID = Dictionary(
            cards.compactMap { card in card.pick.planID.map { ($0.uppercased(), card) } },
            uniquingKeysWith: { first, _ in first }
        )
        let covered = Set(result.today.picks.flatMap(\.children)).count
        let lessons = result.today.picks.count + (input.otherLessons[input.today] ?? 0)
        summary = "\(covered) of \(input.children.count) children have a lesson · "
            + UpNextWords.count(lessons, "lesson")
        noStrandLines = UpNextSubject.allCases.compactMap { subject in
            guard let children = result.noStrand[subject], !children.isEmpty else { return nil }
            return "\(subject.title) has no strand for \(UpNextWords.count(children.count, "child", "children")). "
                + "They're skipped in \(subject.title) until you pick one."
        }
        firstInLine = missingOut.isEmpty ? makeFirstInLine(result.today, loaded: loaded) : missingOut
        preview = makePreview(result.preview, loaded: loaded)
        flagItems = result.flags.map { UpNextFlagItem(flag: $0, line: flagLine($0)) }
        notTodayChildren = input.children.filter { ledger.notToday(on: input.today).contains($0.id) }
    }

    // MARK: - Rows

    /// The Up next card for a lesson on Today's list, when Up next picked it
    /// for today. Nil while the line is off (another day, the Sample Class,
    /// no school) or for a lesson outside it.
    func card(for assignment: CDLessonAssignment) -> Card? {
        guard isActive, let id = assignment.id?.uuidString else { return nil }
        return cardsByPlanID[id.uppercased()]
    }

    /// "Lines · 3 of 7": the lesson's place in its strand, counting only the
    /// strand's lessons (teacher notes and Not a lesson are already left
    /// out). Nil for a lesson outside the line's library.
    func strandPosition(lessonID: String) -> String? {
        guard isActive, let input = loaded?.input else { return nil }
        let lesson = input.lessons[lessonID] ?? input.lessons[lessonID.uppercased()]
            ?? input.lessons[lessonID.lowercased()]
        guard let lesson, let ids = input.strandLessons[lesson.strand],
              let index = ids.firstIndex(of: lesson.id) else { return nil }
        return "\(lesson.strand.sequence) · \(index + 1) of \(ids.count)"
    }

    /// The subject a lesson counts as in the line, for a row with no pick
    /// (History has none of its own: nil).
    func subject(lessonID: String) -> UpNextSubject? {
        guard isActive, let input = loaded?.input else { return nil }
        return (input.lessons[lessonID] ?? input.lessons[lessonID.uppercased()])?.subject
    }

    // MARK: - Cards

    private func makeCards(
        _ picks: [UpNextPick], loaded: UpNextLoader.Loaded, context: NSManagedObjectContext
    ) -> [Card] {
        let checkFirst = checkFirstLines(picks, context: context)
        return picks.map { pick in
            let children = pick.children.map { id in
                UpNextCardChild(id: id, name: names[id] ?? "A child", checkFirst: checkFirst[pick.id]?[id])
            }.sorted { $0.name < $1.name }
            return Card(
                id: pick.id, pick: pick, lessonName: lessonNames[pick.lessonID] ?? "A lesson",
                children: children, planObjectID: pick.planID.flatMap { loaded.plansByID[$0] }
            )
        }
    }

    /// pick id → child → "Check first: <earlier lesson> practice".
    private func checkFirstLines(
        _ picks: [UpNextPick], context: NSManagedObjectContext
    ) -> [String: [String: String]] {
        let requests: [String: WorkToShowFirst.Request] = Dictionary(
            picks.filter { !$0.isGiven }.map { pick in
                (pick.id, WorkToShowFirst.Request(
                    lessonID: pick.lessonID, studentIDs: Set(pick.children.compactMap(UUID.init(uuidString:)))
                ))
            },
            uniquingKeysWith: { first, _ in first }
        )
        guard !requests.isEmpty else { return [:] }
        let lessons = SharedRecordReads.lessons(in: context)
        let found = WorkToShowFirst.find(requests, sequences: WorkToShowFirst.Sequences(lessons: lessons), in: context)
        return found.mapValues { byChild in
            var lines: [String: String] = [:]
            for (child, items) in byChild {
                lines[child.uuidString] = WorkToShowFirst.checkFirstLine(items)
            }
            return lines
        }
    }

    // MARK: - Banners and preview

    private func makeFirstInLine(_ today: UpNextDay, loaded: UpNextLoader.Loaded) -> String {
        let waiting = today.firstInLineNext.compactMap { names[$0] }.sorted()
        guard !waiting.isEmpty, let next = loaded.input.upcomingSchoolDays.first else { return "" }
        return "First in line \(UpNextWords.weekday(next)): \(waiting.joined(separator: ", "))"
    }

    private func makePreview(_ days: [UpNextDay], loaded: UpNextLoader.Loaded) -> [PreviewTile] {
        let planned = Dictionary(days.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
        return loaded.previewDays.map { entry in
            let title = UpNextWords.shortDay(entry.day)
            guard entry.isSchoolDay, let day = planned[entry.day] else {
                return PreviewTile(id: entry.day, title: title, detail: "No school", isSchoolDay: false)
            }
            let targets = day.picks.filter(\.isTarget)
            var detail = UpNextWords.count(day.picks.count, "lesson")
            if let target = targets.first {
                let others = day.picks.count - 1
                detail = "\(lessonNames[target.lessonID] ?? "A lesson") (target)"
                    + (others > 0 ? " · \(others) more" : "")
            }
            return PreviewTile(
                id: entry.day, title: title, detail: detail, isSchoolDay: true, lessonCount: day.picks.count
            )
        }
    }

    private func flagLine(_ flag: UpNextFlag) -> String {
        let name = names[flag.childID] ?? "A child"
        let lesson = lessonNames[flag.lessonID] ?? "this lesson"
        switch flag.kind {
        case .notReadyAgain:
            return "\(name) wasn't ready for \(lessonNames[flag.lessonID] ?? "a lesson") twice. "
                + "Try again, give the lesson before it again, or rest the subject for a week."
        case .oneOnOne:
            return "No group is coming for \(lesson). \(name) may need it one-on-one."
        }
    }
}

/// A question on Up next, with the flag it answers.
struct UpNextFlagItem: Identifiable, Hashable {
    var id: String { "\(flag.kind)|\(flag.childID)|\(flag.lessonID)" }
    let flag: UpNextFlag
    let line: String
}

/// One child on a card.
struct UpNextCardChild: Identifiable, Hashable {
    let id: String
    let name: String
    /// "Check first: Bead frame practice", or nil.
    let checkFirst: String?
}

/// Plain words for counts and days.
enum UpNextWords {
    static func count(_ number: Int, _ one: String, _ many: String? = nil) -> String {
        "\(number) \(number == 1 ? one : (many ?? one + "s"))"
    }

    static func weekday(_ day: Date) -> String {
        day.formatted(.dateTime.weekday(.wide))
    }

    static func shortDay(_ day: Date) -> String {
        day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}
