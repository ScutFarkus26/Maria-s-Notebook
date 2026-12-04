// ThisWeekModel.swift
// What Today's This week card and its sheet show for one week (plan "Jewish
// school add-on", step 5; mockup boards 3 and 4): the parsha, its passage and
// topics, Danny's lessons linked to it or to a chag that week with where each
// stands, what comes up (chagim, Rosh Chodesh) and Hebrew birthdays.
// Read once per week shown; the views draw from it.

import CoreData
import Foundation

struct ThisWeekModel {

    /// One lesson linked to the week.
    struct Linked: Identifiable {
        let lesson: CDLesson
        /// The keys it is linked to that week, with their notes.
        let connections: [CDParshaConnection]
        let standing: LinkStanding

        var id: NSManagedObjectID { lesson.objectID }

        /// "Geography · Pharaoh's dream by the river · planned Wed, 4 children".
        var detail: String {
            var parts = [lesson.area.trimmed()]
            if let note = connections.compactMap(\.note).first(where: { !$0.isEmpty }) { parts.append(note) }
            parts.append(Self.describe(standing))
            if let adapted = AdaptedLessons.mark(for: lesson) { parts.append(adapted) }
            return parts.filter { !$0.isEmpty }.joined(separator: " · ")
        }

        static func describe(_ standing: LinkStanding) -> String {
            let weekday = Date.FormatStyle(calendar: HebrewParshaService.gregorian).weekday(.abbreviated)
            switch standing {
            case let .given(day, children):
                return "given \(day.formatted(weekday)) to \(children == 1 ? "1 child" : "\(children) children")"
            case let .planned(day?, children):
                return "planned \(day.formatted(weekday)), \(children == 1 ? "1 child" : "\(children) children")"
            case let .planned(nil, children):
                return "in the Inbox for \(children == 1 ? "1 child" : "\(children) children")"
            case .notPlanned:
                return "not planned"
            }
        }
    }

    /// Something coming: a chag, or Rosh Chodesh.
    struct Coming: Identifiable, Hashable {
        let id: String
        let when: String
        let what: String
    }

    /// A child's Hebrew birthday that falls in the week.
    struct Birthday: Identifiable, Hashable {
        let id: UUID
        let name: String
        let day: Date
        let hebrewDay: String
        let bornAfterSunset: Bool
    }

    let week: JewishWeek
    let linked: [Linked]
    let coming: [Coming]
    let birthdays: [Birthday]

    var metadata: ParshaMetadata? { week.parshaKey.flatMap(ParshaMetadataService.metadata(forKey:)) }

    /// The chag that touches the week or comes next, within six weeks.
    var headlineChag: ChagCalendar.Occurrence? { week.chagim.first }

    // MARK: - Reading

    /// Reads the week holding `date`. `today` decides whether an Inbox plan
    /// counts (only for this week and later) and what "in 3 weeks" means;
    /// `includesBirthdays` leaves the children out when that part is off.
    @MainActor
    static func load(
        week: JewishWeek, today: Date = Date(), includesBirthdays: Bool = true,
        in context: NSManagedObjectContext
    ) -> ThisWeekModel {
        let calendar = HebrewParshaService.gregorian
        let all = ParshaConnectionService.allConnections(in: context)
        let thisWeek = ParshaConnectionService.connections(all, forParsha: week.parshaKey, chagim: week.chagKeys)
        var byLesson: [NSManagedObjectID: [CDParshaConnection]] = [:]
        for connection in thisWeek {
            guard let lesson = connection.lesson else { continue }
            byLesson[lesson.objectID, default: []].append(connection)
        }
        let ids = Set(byLesson.values.compactMap { $0.first?.lesson?.id?.uuidString })
        let activity = ParshaLinkActivity(lessonIDs: ids, in: context)
        let countsInbox = week.shabbat >= calendar.startOfDay(for: today)
        let linked = byLesson.values.compactMap { connections -> Linked? in
            guard let lesson = connections.first?.lesson, let id = lesson.id?.uuidString else { return nil }
            return Linked(
                lesson: lesson, connections: connections.sorted(by: ParshaConnectionService.inYearOrder),
                standing: activity.standing(of: id, in: week, countsInbox: countsInbox)
            )
        }
        .sorted { lhs, rhs in
            if lhs.lesson.area != rhs.lesson.area { return lhs.lesson.area < rhs.lesson.area }
            return lhs.lesson.sortIndex < rhs.lesson.sortIndex
        }
        return ThisWeekModel(
            week: week, linked: linked,
            coming: coming(after: week, today: today, connections: all),
            birthdays: includesBirthdays ? birthdays(in: week, context: context) : []
        )
    }

    /// The chagim in the week and the six weeks after it (with how many of
    /// Danny's lessons each is linked to), and Rosh Chodesh this week and next.
    static func coming(after week: JewishWeek, today: Date, connections: [CDParshaConnection]) -> [Coming] {
        let calendar = HebrewParshaService.gregorian
        let weekday = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.wide)
        let end = calendar.date(byAdding: .day, value: 42, to: week.shabbat) ?? week.shabbat
        func when(_ day: Date) -> String {
            if week.contains(day) { return day.formatted(weekday) }
            let weeks = ((calendar.dateComponents([.day], from: week.shabbat, to: day).day ?? 0) + 6) / 7
            return weeks <= 1 ? "Next week" : "In \(weeks) weeks"
        }
        var items: [(Date, Coming)] = []
        for occurrence in ChagCalendar.occurrences(from: week.sunday, through: end) {
            let count = connections.filter { $0.key == occurrence.chag.key }.count
            var what = occurrence.chag.name
            if occurrence.start < week.sunday, week.contains(occurrence.end) { what += " ends" }
            if count > 0 { what += ": \(count) of your lessons linked" }
            let day = max(occurrence.start, week.sunday)
            items.append((day, Coming(id: "\(occurrence.chag.key)-\(occurrence.start)", when: when(day), what: what)))
        }
        let nextWeek = calendar.date(byAdding: .day, value: 7, to: week.shabbat) ?? week.shabbat
        for (day, month) in ChagCalendar.roshChodeshDays(from: week.sunday, through: nextWeek) {
            items.append((day, Coming(id: "rc-\(day)", when: when(day), what: "Rosh Chodesh \(month)")))
        }
        return items.sorted { $0.0 < $1.0 }.map(\.1)
    }

    /// Enrolled children (test students left out) whose Hebrew birthday
    /// falls in the week.
    @MainActor
    static func birthdays(in week: JewishWeek, context: NSManagedObjectContext) -> [Birthday] {
        let calendar = AppCalendar.shared
        let students = DataQueryService(context: context).fetchAllStudents(excludeTest: true)
        return students.compactMap { student -> Birthday? in
            guard let id = student.id, let birthday = student.birthday,
                  let hebrew = HebrewBirthday(birthday: birthday, bornAfterSunset: student.bornAfterSunset),
                  case let day = hebrew.nextOccurrence(onOrAfter: week.sunday, calendar: calendar),
                  week.contains(day),
                  let hebrewDay = HebrewBirthday.englishDayAndMonth(on: day, calendar: calendar) else { return nil }
            return Birthday(
                id: id, name: student.shortName, day: day, hebrewDay: hebrewDay,
                bornAfterSunset: student.bornAfterSunset
            )
        }
        .sorted { $0.day < $1.day }
    }
}
