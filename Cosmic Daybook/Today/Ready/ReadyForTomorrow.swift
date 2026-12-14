// ReadyForTomorrow.swift
// "Ready for <day>" (plan "Ready for tomorrow"): everything the guide needs
// for the next school day, read once into one plain value that the wrap-up
// section, the Wrap Up sheet and every print read. Nothing here is saved:
// the run-through is for reading, and a shelf row tapped only fades for
// that viewing.
//
// - The day: the lessons by time with the class's blocks and the children's
//   groups in gray, morning and afternoon.
// - Run through before you go: Look over (lessons with no write-up,
//   clashes, children not ready, reminders) and Check the shelf (each
//   lesson's materials, each item once).
// - Children getting ready: each child's open practice and follow-up on the
//   strand before her lesson that day.
//
// The pure rules are here and tested (`ReadyForTomorrowTests`); the store
// reads are in +Loading.

import CoreData
import Foundation

struct ReadyForTomorrow {

    /// One lesson of the day.
    struct Lesson: Identifiable {
        let id: String
        let lessonID: UUID?
        /// The lesson's name, or "Racks and tubes" when it has a nickname.
        let name: String
        let fullName: String
        let childIDs: [UUID]
        /// "Maya S, Theo R".
        let childNames: String
        /// Minutes after midnight; nil with no set or estimated time.
        let start: Int?
        /// An Up next estimate rather than a time the guide set.
        let isEstimate: Bool
        /// The plan on the calendar, when there is one (Move acts on it).
        let planObjectID: NSManagedObjectID?
        /// It has a write-up (`LessonPlanDocument` finds pages).
        let hasPages: Bool
        let materials: [String]
        let practiceLine: String?
        /// "2 of 3 ready"; nil with no check.
        var readyLine: String?
        /// The children not ready: Not yet first, one line each.
        var notReady: [NotReady] = []
        /// Each child's open practice and follow-up on the strand.
        var openWork: [ChildWork] = []

        /// "9:40", "~9:40", or "No set time".
        var timeText: String {
            guard let start else { return "No set time" }
            return (isEstimate ? "~" : "") + UpNextRunningWords.time(start)
        }
    }

    struct NotReady: Hashable {
        let childName: String
        let readiness: LessonReadiness
        /// "Noa's practice is needed first."
        let reason: String
    }

    struct ChildWork: Hashable {
        let childID: UUID
        let childName: String
        let work: String
    }

    /// One line of the day: a lesson or a block.
    struct DayLine: Identifiable, Hashable {
        let id: String
        let start: Int
        /// "9:40" or "11:30–12:30".
        let time: String
        let title: String
        let detail: String
        let isBlock: Bool
    }

    /// One thing to look over.
    struct LookOver: Identifiable, Hashable {
        let id: String
        let text: String
        let kind: ReadyLookOverKind
    }

    /// A clash line and the plan Move acts on.
    struct Clash {
        let text: String
        let plan: NSManagedObjectID?
    }

    /// One lesson as the block-clash rule reads it.
    struct TimedLesson {
        let name: String
        let start: Int?
        let plan: NSManagedObjectID?
    }

    /// One lesson's ready check, as the page reads it.
    struct Readiness {
        let line: String
        let notReady: [NotReady]
        let openWork: [ChildWork]
    }

    /// One lesson's materials on the shelf list.
    struct ShelfGroup: Identifiable, Hashable {
        /// The lesson's id on the day (two groups can share a lesson's name).
        let id: String
        let lessonName: String
        let items: [String]
    }

    /// "Noa S · Bead frame · 9:40".
    struct GettingReady: Identifiable, Hashable {
        /// The lesson's id on the day and the line's place under it: names
        /// and titles can repeat.
        let id: String
        let childName: String
        let work: String
        let lessonName: String
        let time: String
        /// What a child's slip says to do: the work's title, or the lesson's
        /// practice line when the work is only named for the lesson.
        let slipWork: String
    }

    let day: Date
    /// "Monday", "Tomorrow".
    let dayName: String
    var lessons: [Lesson] = []
    var blocks: [DayLine] = []
    /// "Absent: Ora K", "Leaves early: Lucy B, 1:30".
    var goodToKnow: [String] = []
    /// To-dos, the day note and booked meetings: the guide's own, never on
    /// the day sheet for an assistant or a sub.
    var reminders: [String] = []
    /// The day's calendar events ("Book Club at 9:00"): on the day sheet too.
    var events: [String] = []
    var clashes: [Clash] = []

    /// "Ready for Monday".
    var title: String { "Ready for \(dayName)" }

    /// Dates as the day itself is read: on the classroom's calendar and
    /// clock (`AppCalendar.shared`), not the device's zone.
    static func dateStyle(calendar: Calendar = AppCalendar.shared) -> Date.FormatStyle {
        Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
    }

    /// "Mon, Dec 14 · 5 lessons · Kodesh · Book Club".
    var subtitle: String {
        let date = day.formatted(Self.dateStyle().weekday(.abbreviated).month(.abbreviated).day())
        let count = lessons.count == 1 ? "1 lesson" : "\(lessons.count) lessons"
        var seen = Set<String>()
        let groups = blocks.filter { $0.isBlock && !$0.detail.isEmpty }
            .map(\.title).filter { seen.insert($0.lowercased()).inserted }
        return ([date, count] + groups).joined(separator: " · ")
    }
}

/// What Look over offers on a line.
enum ReadyLookOverKind: Hashable {
    /// No write-up: Open lesson.
    case noPages(lessonID: UUID)
    /// A clash or a child double-booked: Move, when there is a plan.
    case clash(plan: NSManagedObjectID?)
    /// A child not ready (Not yet or Almost).
    case notReady
    /// A to-do, the day note, a meeting, a calendar event.
    case reminder
}

// MARK: - The rules

extension ReadyForTomorrow {

    /// The day's lines by start: the lessons with a time and the blocks.
    /// Lessons with no time are left out here (`untimed` lists them).
    var dayLines: [DayLine] {
        let timed = lessons.compactMap { lesson -> DayLine? in
            guard let start = lesson.start else { return nil }
            return DayLine(id: "lesson|\(lesson.id)", start: start, time: lesson.timeText,
                           title: lesson.name, detail: lesson.childNames, isBlock: false)
        }
        return (timed + blocks).sorted { ($0.start, $0.isBlock ? 0 : 1) < ($1.start, $1.isBlock ? 0 : 1) }
    }

    var morning: [DayLine] { dayLines.filter { $0.start < ScheduleDayHalf.noon } }
    var afternoon: [DayLine] { dayLines.filter { $0.start >= ScheduleDayHalf.noon } }
    var untimed: [Lesson] { lessons.filter { $0.start == nil } }

    /// The lessons in time order, untimed last.
    var lessonsByTime: [Lesson] {
        lessons.enumerated().sorted { lhs, rhs in
            switch (lhs.element.start, rhs.element.start) {
            case let (left?, right?): left == right ? lhs.offset < rhs.offset : left < right
            case (.some, .none): true
            case (.none, .some): false
            case (.none, .none): lhs.offset < rhs.offset
            }
        }.map(\.element)
    }

    /// What to look over, in order: write-ups, clashes, children not ready,
    /// then reminders.
    var lookOver: [LookOver] {
        var items: [LookOver] = []
        for lesson in lessonsByTime where !lesson.hasPages {
            guard let lessonID = lesson.lessonID else { continue }
            items.append(LookOver(
                id: "pages|\(lesson.id)", text: "\(lesson.name) has no write-up yet.",
                kind: .noPages(lessonID: lessonID)
            ))
        }
        for (index, clash) in clashes.enumerated() {
            items.append(LookOver(id: "clash|\(index)", text: clash.text, kind: .clash(plan: clash.plan)))
        }
        for lesson in lessonsByTime {
            for (index, child) in lesson.notReady.enumerated() {
                items.append(LookOver(
                    id: "ready|\(lesson.id)|\(index)",
                    text: "\(child.readiness.title) for \(lesson.name): \(child.reason)", kind: .notReady
                ))
            }
        }
        for (index, reminder) in reminders.enumerated() {
            items.append(LookOver(id: "reminder|\(index)", text: reminder, kind: .reminder))
        }
        for (index, event) in events.enumerated() {
            items.append(LookOver(id: "event|\(index)", text: event, kind: .reminder))
        }
        return items
    }

    /// Each lesson's materials, in time order; an item an earlier lesson
    /// already lists (case and spacing aside) isn't listed again, and a
    /// lesson left with none adds no group.
    var shelf: [ShelfGroup] {
        let lessons = lessonsByTime
        return Self.shelf(lessons.map { ($0.name, $0.materials) }, ids: lessons.map(\.id))
    }

    /// `ids` names each lesson's group; without one, its place in the list.
    static func shelf(_ lessons: [(name: String, materials: [String])], ids: [String] = []) -> [ShelfGroup] {
        var seen = Set<String>()
        return lessons.enumerated().compactMap { index, lesson in
            let items = lesson.materials.filter { item in
                let key = item.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
                return !key.isEmpty && seen.insert(key).inserted
            }
            let id = index < ids.count ? ids[index] : "\(index)"
            return items.isEmpty ? nil : ShelfGroup(id: id, lessonName: lesson.name, items: items)
        }
    }

    /// Each child with open work before her lesson that day, by lesson time,
    /// then name.
    var gettingReady: [GettingReady] {
        lessonsByTime.flatMap { lesson in
            lesson.openWork.enumerated().map { index, work in
                GettingReady(id: "\(lesson.id)|\(index)", childName: work.childName, work: work.work,
                             lessonName: lesson.name, time: lesson.timeText,
                             slipWork: Self.slipWork(work.work, lesson: lesson))
            }
            .sorted { $0.childName.localizedCaseInsensitiveCompare($1.childName) == .orderedAscending }
        }
    }

    /// Whether some child on the day's lessons has nothing open before them
    /// (the "Everyone else is ready" line).
    var someoneHasNothingOpen: Bool {
        let waiting = Set(lessons.flatMap(\.openWork).map(\.childID))
        return lessons.flatMap(\.childIDs).contains { !waiting.contains($0) }
    }
}

extension ReadyForTomorrow {

    /// The work as a slip words it: a title that only repeats a lesson's name
    /// (or is empty) gives way to that lesson's practice line, when it has one.
    static func slipWork(_ work: String, lesson: Lesson) -> String {
        let title = work.trimmed()
        guard let line = lesson.practiceLine else { return title.isEmpty ? lesson.name : title }
        let generic = title.isEmpty || [lesson.name, lesson.fullName].contains {
            $0.caseInsensitiveCompare(title) == .orderedSame
        }
        return generic ? "\(lesson.name): \(line)" : title
    }

    /// The not-ready lines and open work of one check: Not yet and Almost
    /// only, Not yet first, one line each.
    static func readiness(_ check: LessonReadyCheck, ids: [String: UUID]) -> Readiness {
        let notReady = check.exceptions.compactMap { child -> NotReady? in
            guard let reason = child.reason(exempt: check.exempt) else { return nil }
            return NotReady(childName: child.name, readiness: child.readiness(exempt: check.exempt), reason: reason)
        }
        let openWork = check.children.flatMap { child in
            child.openWork.compactMap { work -> ChildWork? in
                guard let id = ids[child.id.uppercased()] ?? UUID(uuidString: child.id) else { return nil }
                return ChildWork(childID: id, childName: child.name, work: work.title)
            }
        }
        return Readiness(line: check.summary, notReady: notReady, openWork: openWork)
    }

    /// The class's blocks and the children's groups of a timing day as gray
    /// lines, each once (Up next's day sheet's rule).
    static func blockLines(_ day: UpNextTimingDay, names: [String: String]) -> [DayLine] {
        var seen = Set<String>()
        return (day.classBlocks + day.childrenBusy)
            .filter { $0.title != "not available" && $0.end > $0.start }
            .filter { seen.insert("\($0.title)|\($0.start)").inserted }
            .map { busy in
                let who = busy.children.map { names[$0] ?? "A child" }.sorted()
                let title = busy.title == "leaving early" ? "Leaving early" : busy.title
                return DayLine(
                    id: "block|\(busy.title)|\(busy.start)", start: busy.start,
                    time: "\(UpNextRunningWords.time(busy.start))–\(UpNextRunningWords.time(busy.end))",
                    title: title, detail: PresentationSessionSummary.list(who), isBlock: true
                )
            }
    }

    /// A lesson whose set time falls in one of the class's blocks (lunch,
    /// quiet time): "Fractions 2 at 1:00 falls in Quiet time."
    static func blockClashes(lessons: [TimedLesson], blocks: [UpNextBusy]) -> [Clash] {
        lessons.compactMap { lesson in
            guard let start = lesson.start,
                  let block = blocks.first(where: { $0.start <= start && start < $0.end }) else { return nil }
            return Clash(
                text: "\(lesson.name) at \(UpNextRunningWords.time(start)) falls in \(block.title).", plan: lesson.plan
            )
        }
    }

    /// "Book Club at 9:00", "All day: Field trip", or just "Book Club" for
    /// a timed event with no start.
    static func eventLine(title: String, start: Date?, isAllDay: Bool, calendar: Calendar) -> String {
        let name = title.trimmed().isEmpty ? "An event" : title.trimmed()
        if isAllDay { return "All day: \(name)" }
        guard let start else { return name }
        let minute = calendar.component(.hour, from: start) * 60 + calendar.component(.minute, from: start)
        return "\(name) at \(UpNextRunningWords.time(minute))"
    }
}
