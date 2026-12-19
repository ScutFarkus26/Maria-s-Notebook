// UpNextStrandBoardGroups.swift
// The Up next page's Board (List · Board · Calendar · Children): this
// week's lessons as one column per subject, a small heading for each strand,
// the lessons in album order. A lesson given this week is ticked and struck
// through; one a child wasn't ready for earlier this week and that now comes
// later reads "Not given Fri → Tue ~1:30"; the rest show their day and time.
// Each column counts given / planned. Pure: the board hands it the running
// list (already filtered to one child, when one is picked), the lessons given
// on the week's earlier days and each lesson's place in the library, as plain
// values. Nothing here is saved.

import Foundation

enum UpNextStrandBoardGroups {

    /// Where a lesson sits in the library.
    struct Place: Hashable {
        /// The lesson's name, for the lessons given earlier this week.
        var name: String
        /// The area as filed: the board's column ("Math").
        var area: String
        /// Its strand: the strand record's id, else its sequence name; nil
        /// for a lesson filed under no strand.
        var strandKey: String?
        /// "Multiples"; empty for none.
        var strandName: String
        /// The strand's place among the area's strands (`CDStrand.orderIndex`);
        /// nil when it has no record.
        var strandOrder: Int64?
        /// The lesson's place in its strand: album order (`LessonOrder`).
        var order: LessonOrder.Key
    }

    /// One group's lesson given on an earlier day this week: it isn't on the
    /// running list, which holds today's given lessons only.
    struct GivenEarlier: Hashable {
        var lessonID: String
        var lessonName: String
        /// Upper-cased child ids.
        var children: [String]
        var childNames: String
        /// Start of the day it was given.
        var day: Date
    }

    /// The week the board covers: from its first day (`start`) on, as seen
    /// from `today`.
    struct Week {
        var start: Date
        var today: Date
        var calendar: Calendar

        init(start: Date, today: Date, calendar: Calendar) {
            self.start = calendar.startOfDay(for: start)
            self.today = calendar.startOfDay(for: today)
            self.calendar = calendar
        }

        /// The calendar week holding `today`.
        init(of today: Date, calendar: Calendar) {
            let start = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
            self.init(start: start, today: today, calendar: calendar)
        }
    }

    enum Status: Hashable {
        case given
        case planned
        /// Not given on this day (a child on it was marked Not ready), and
        /// now planned later.
        case notGiven(Date)
    }

    /// One lesson on the board.
    struct Card: Identifiable, Hashable {
        var id: String { row.id }
        /// What a click or tap opens: the running list's row, or one made for
        /// a lesson given earlier this week (no plan; the lesson's page).
        let row: UpNextRunningRow
        let status: Status
        /// "Given Thu", "Mon ~1:50", "Not given Fri → Tue ~1:30".
        let when: String
        /// When it was or will be given: the order of one lesson's cards.
        let sortDate: Date

        var isGiven: Bool { status == .given }
    }

    /// One strand's heading and its lessons in album order.
    struct StrandGroup: Identifiable, Hashable {
        let id: String
        /// Nil for lessons filed under no strand: no heading.
        let title: String?
        let cards: [Card]
    }

    /// One subject.
    struct Column: Identifiable, Hashable {
        let id: String
        /// "Math"; "Other" for lessons the library no longer has.
        let title: String
        /// The area as filed, for its color; empty for Other.
        let area: String
        let strands: [StrandGroup]
        let given: Int
        let planned: Int

        /// "3/7": given of planned.
        var count: String { "\(given)/\(planned)" }
        var progress: Double { planned == 0 ? 0 : Double(given) / Double(planned) }
    }

    // MARK: - Cards

    /// The week's cards: every row on `list` and every lesson in
    /// `givenEarlier` that has `child` on it (all of them for nil).
    /// `notReady` is child → lesson → the days she was marked Not ready on it
    /// (`UpNextInput.notReady`); a row not given yet that names her, with a
    /// day this week before its own, is Not given. So is a row Done for the
    /// Day moved off an earlier day this week (`movedOff`, the ledger's
    /// `daysDone`: each day with the lessons it moved).
    static func cards(
        list: UpNextRunningList, givenEarlier: [GivenEarlier], only child: String?,
        notReady: [String: [String: [Date]]], movedOff: [Date: [UpNextToken]] = [:], week: Week
    ) -> [Card] {
        let child = child?.uppercased()
        let marks = uppercased(notReady)
        let rows = list.rows.map { row in card(for: row, list: list, marks: marks, movedOff: movedOff, week: week) }
        let earlier = givenEarlier
            .filter { given in child.map { given.children.contains($0) } ?? true }
            .map { given in card(for: given, week: week) }
        return earlier + rows
    }

    private static func card(
        for row: UpNextRunningRow, list: UpNextRunningList, marks: [String: [String: [Date]]],
        movedOff: [Date: [UpNextToken]], week: Week
    ) -> Card {
        let (weekStart, today, calendar) = (week.start, week.today, week.calendar)
        let day = row.timed.dayIndex.flatMap { list.days.indices.contains($0) ? list.days[$0].day : nil }
        let sortDate = day.flatMap { calendar.date(byAdding: .minute, value: row.timed.start, to: $0) }
            ?? .distantFuture
        if row.isGiven {
            let word = dayWord(today, today: today, calendar: calendar, lower: true)
            return Card(row: row, status: .given, when: "Given " + word, sortDate: sortDate)
        }
        let planned = day.map { day in
            "\(dayWord(day, today: today, calendar: calendar)) \(UpNextRunningWords.time(of: row.timed))"
        }
        let before = day.map(calendar.startOfDay(for:)) ?? .distantFuture
        let lesson = row.lessonID.uppercased()
        let markedDays = row.children.flatMap { marks[$0]?[lesson] ?? [] }
        let movedDays = movedOff.filter { $0.value.contains { $0.sameLesson(as: row.token) } }.map(\.key)
        let notGivenOn = row.isStarted ? nil : (markedDays + movedDays)
            .map(calendar.startOfDay(for:))
            .filter { $0 >= weekStart && $0 < before && $0 <= today }
            .max()
        if let notGivenOn {
            let from = dayWord(notGivenOn, today: today, calendar: calendar, lower: true)
            return Card(
                row: row, status: .notGiven(notGivenOn),
                when: "Not given \(from) → \(planned ?? "later")", sortDate: sortDate
            )
        }
        return Card(row: row, status: .planned, when: planned ?? "Later", sortDate: sortDate)
    }

    private static func card(for given: GivenEarlier, week: Week) -> Card {
        let token = UpNextToken(planID: nil, lessonID: given.lessonID, children: given.children)
        // The token's made-up plan id only keeps the card's id apart from
        // the same group's lesson on another day; the row names no plan, so
        // it opens the lesson's page alone.
        let row = UpNextRunningRow(
            token: UpNextToken(
                planID: "given-" + String(Int(given.day.timeIntervalSinceReferenceDate)),
                lessonID: token.lessonID, children: token.children
            ),
            lessonID: given.lessonID, lessonName: given.lessonName, children: token.children,
            childNames: given.childNames, planID: nil, isPinned: false, length: 0,
            timed: UpNextTimedItem(id: token.text, dayIndex: nil, state: .given(start: nil, end: 0))
        )
        let word = dayWord(given.day, today: week.today, calendar: week.calendar, lower: true)
        return Card(row: row, status: .given, when: "Given " + word, sortDate: given.day)
    }

    /// "Today", "Tomorrow", else the short weekday ("Mon"); `lower` gives
    /// "today" after "Given".
    static func dayWord(_ day: Date, today: Date, calendar: Calendar, lower: Bool = false) -> String {
        let word = UpNextRunningWords.dayName(day, today: today, calendar: calendar)
        if calendar.isDate(day, inSameDayAs: today) { return lower ? "today" : word }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: today)),
           calendar.isDate(day, inSameDayAs: yesterday) { return lower ? "yesterday" : "Yesterday" }
        if word == "Tomorrow" { return lower ? "tomorrow" : word }
        var format = Date.FormatStyle.dateTime.weekday(.abbreviated)
        format.calendar = calendar
        format.timeZone = calendar.timeZone
        return day.formatted(format)
    }

    private static func uppercased(_ marks: [String: [String: [Date]]]) -> [String: [String: [Date]]] {
        var result: [String: [String: [Date]]] = [:]
        for (child, lessons) in marks {
            for (lesson, days) in lessons {
                result[child.uppercased(), default: [:]][lesson.uppercased(), default: []] += days
            }
        }
        return result
    }

    // MARK: - Columns

    /// The cards by subject, then strand, in album order. A subject with no
    /// card has no column. `areaOrder` is the library's order of areas; an
    /// area it doesn't name comes after, by name, and lessons the library no
    /// longer has go last, under Other.
    static func columns(_ cards: [Card], places: [String: Place], areaOrder: [String]) -> [Column] {
        let place = { (card: Card) in places[card.row.lessonID.uppercased()] ?? places[card.row.lessonID] }
        let byArea = Dictionary(grouping: cards) { card in place(card).map { fold($0.area) } ?? "" }
        let order = Dictionary(areaOrder.enumerated().map { (fold($0.element), $0.offset) }) { first, _ in first }
        let columns = byArea.map { key, cards -> Column in
            let area = cards.lazy.compactMap { place($0)?.area.trimmingCharacters(in: .whitespaces) }.first ?? ""
            return Column(
                id: key.isEmpty ? "other" : key, title: area.isEmpty ? "Other" : area, area: area,
                strands: strands(cards, place: place),
                given: cards.count(where: \.isGiven), planned: cards.count
            )
        }
        return columns.sorted { lhs, rhs in
            let left = lhs.area.isEmpty ? (2, 0) : order[fold(lhs.area)].map { (0, $0) } ?? (1, 0)
            let right = rhs.area.isEmpty ? (2, 0) : order[fold(rhs.area)].map { (0, $0) } ?? (1, 0)
            if left != right { return left < right }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    private static func strands(_ cards: [Card], place: (Card) -> Place?) -> [StrandGroup] {
        let byStrand = Dictionary(grouping: cards) { card in place(card)?.strandKey.map(fold) ?? "" }
        let groups = byStrand.map { key, cards -> (group: StrandGroup, order: Int64?) in
            let first = cards.lazy.compactMap(place).first
            let name = first?.strandName.trimmingCharacters(in: .whitespaces) ?? ""
            let sorted = cards.sorted { lhs, rhs in
                if let left = place(lhs)?.order, let right = place(rhs)?.order, left != right {
                    return LessonOrder.precedes(left, right)
                }
                if lhs.sortDate != rhs.sortDate { return lhs.sortDate < rhs.sortDate }
                return lhs.id < rhs.id
            }
            let group = StrandGroup(id: key.isEmpty ? "none" : key, title: key.isEmpty || name.isEmpty ? nil : name,
                                    cards: sorted)
            return (group, key.isEmpty ? nil : first?.strandOrder)
        }
        return groups.sorted { lhs, rhs in
            // Lessons under no strand last.
            if (lhs.group.title == nil) != (rhs.group.title == nil) { return rhs.group.title == nil }
            let left = lhs.order ?? .max
            let right = rhs.order ?? .max
            if left != right { return left < right }
            let byName = (lhs.group.title ?? "").localizedCaseInsensitiveCompare(rhs.group.title ?? "")
            if byName != .orderedSame { return byName == .orderedAscending }
            return lhs.group.id < rhs.group.id
        }.map(\.group)
    }

    private static func fold(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespaces).folding(options: .caseInsensitive, locale: nil)
    }
}
