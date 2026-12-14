// SidebarComingUp.swift
// The Mac sidebar's "Coming up" list (sidebar style B, 2026-12-12; no box
// since style A, 2026-12-13): up to
// five lines for the next seven school days, from the booked meetings and the
// school calendar (its ★ events and its no-school days). Read-only, no new
// data: it reads the same records Today and Whole class › Coming up read.

import Combine
import CoreData
import SwiftUI

enum SidebarComingUp {
    /// The most lines the panel shows.
    static let limit = 5
    /// How many school days ahead it looks, today included.
    static let schoolDays = 7

    /// Where a line opens.
    enum Target: Hashable {
        /// A booked meeting: opens the child's page.
        case student(UUID)
        /// A calendar line: opens Settings › School calendar.
        case schoolCalendar
    }

    struct Item: Identifiable, Hashable {
        let day: Date
        let text: String
        let target: Target
        var id: String { "\(day.timeIntervalSinceReferenceDate)-\(text)" }
    }

    /// What the builder reads, already fetched.
    struct Meeting: Hashable {
        let day: Date
        let studentIDs: [UUID]
        let names: [String]
    }

    struct NoSchoolDay: Hashable {
        let day: Date
        let reason: String?
    }

    /// The panel's lines in day order; on one day the no-school line first,
    /// then the calendar's events, then meetings. At most `limit`.
    static func items(
        meetings: [Meeting],
        events: [WholeClassEvents.Event],
        noSchoolDays: [NoSchoolDay],
        calendar: Calendar = AppCalendar.shared
    ) -> [Item] {
        var lines: [(rank: Int, item: Item)] = []
        lines += noSchoolLines(noSchoolDays, calendar: calendar).map { (0, $0) }
        lines += events.map { (1, Item(day: calendar.startOfDay(for: $0.day), text: $0.text, target: .schoolCalendar)) }
        lines += meetings.compactMap { meeting in
            guard let first = meeting.studentIDs.first else { return nil }
            let who = meeting.names.isEmpty ? "a child" : meeting.names.joined(separator: ", ")
            let day = calendar.startOfDay(for: meeting.day)
            return (2, Item(day: day, text: "Meeting with \(who)", target: .student(first)))
        }
        return lines
            .enumerated()
            .sorted { lhs, rhs in
                if lhs.element.item.day != rhs.element.item.day { return lhs.element.item.day < rhs.element.item.day }
                if lhs.element.rank != rhs.element.rank { return lhs.element.rank < rhs.element.rank }
                return lhs.offset < rhs.offset
            }
            .prefix(limit)
            .map(\.element.item)
    }

    /// One line per stretch of days off: "Winter break begins" on its first
    /// day, the reason alone for a single day. Days with the same reason less
    /// than four days apart (a weekend between) are one stretch.
    private static func noSchoolLines(_ days: [NoSchoolDay], calendar: Calendar) -> [Item] {
        let sorted = days.map { NoSchoolDay(day: calendar.startOfDay(for: $0.day), reason: $0.reason) }
            .sorted { $0.day < $1.day }
        var items: [Item] = []
        for (index, day) in sorted.enumerated() {
            let reason = label(day.reason)
            func sameStretch(_ other: NoSchoolDay?, _ apart: (Date, Date)) -> Bool {
                guard let other, label(other.reason) == reason else { return false }
                let gap = calendar.dateComponents([.day], from: apart.0, to: apart.1).day ?? .max
                return gap < 4
            }
            let previous = index > 0 ? sorted[index - 1] : nil
            if let previous, sameStretch(previous, (previous.day, day.day)) { continue }
            let next = index + 1 < sorted.count ? sorted[index + 1] : nil
            let continues = next.map { sameStretch($0, (day.day, $0.day)) } ?? false
            items.append(Item(day: day.day, text: continues ? "\(reason) begins" : reason, target: .schoolCalendar))
        }
        return items
    }

    /// A day off's reason, or "No school".
    private static func label(_ reason: String?) -> String {
        let text = (reason ?? "").trimmed()
        return text.isEmpty ? "No school" : text
    }

    /// "Mon" for a day before next week starts, "Dec 25" after.
    static func dayLabel(_ day: Date, today: Date = Date(), calendar: Calendar = AppCalendar.shared) -> String {
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: today)
        if let thisWeek, day < thisWeek.end {
            return day.formatted(.dateTime.weekday(.abbreviated))
        }
        return day.formatted(.dateTime.month(.abbreviated).day())
    }

    /// Fetches the window's records on `context` and builds the lines. Three
    /// small fetches over about a week and a half of days.
    @MainActor
    static func load(in context: NSManagedObjectContext, roster: RosterStore, today: Date = Date()) -> [Item] {
        let calendar = AppCalendar.shared
        let first = calendar.startOfDay(for: today)
        var last = SchoolCalendarService.shared.schoolDaySync(onOrAfter: first, using: context)
        for _ in 1..<schoolDays {
            last = SchoolCalendarService.shared.nextSchoolDaySync(after: last, using: context)
        }
        guard let end = calendar.date(byAdding: .day, value: 1, to: last) else { return [] }

        let meetingRequest = CDFetchRequest(CDScheduledMeeting.self)
        meetingRequest.predicate = NSPredicate(format: "date >= %@ AND date < %@", first as NSDate, end as NSDate)
        let meetings: [Meeting] = context.safeFetch(meetingRequest).compactMap { meeting in
            guard let day = meeting.date else { return nil }
            let ids = meeting.allStudentIDs.compactMap(UUID.init(uuidString:))
            return Meeting(day: day, studentIDs: ids, names: ids.compactMap { roster.student(id: $0)?.shortName })
        }

        let offRequest = CDFetchRequest(CDNonSchoolDay.self)
        offRequest.predicate = NSPredicate(format: "date >= %@ AND date < %@", first as NSDate, end as NSDate)
        let noSchool = context.safeFetch(offRequest).compactMap { day in
            day.date.map { NoSchoolDay(day: $0, reason: day.reason) }
        }

        let days = calendar.dateComponents([.day], from: first, to: last).day ?? 0
        let events = WholeClassEvents.comingUp(in: context, from: first, days: days)
        return items(meetings: meetings, events: events, noSchoolDays: noSchool, calendar: calendar)
    }

    /// The entities whose changes can move a line.
    nonisolated static let watchedEntities: Set<String> = ["ScheduledMeeting", "DayPad", "NonSchoolDay"]
}

/// The panel itself: no box (sidebar style A, 2026-12-13), a thin line, the
/// small "Coming up" heading, then a line per item: the day in a darker accent in
/// a fixed-width column, the words on one line. Hidden when nothing's coming.
struct SidebarComingUpPanel: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dependencies) private var dependencies
    @Environment(\.appRouter) private var appRouter
    /// Selecting Settings goes through the sidebar's own selection.
    let selectSettings: () -> Void
    @State private var items: [SidebarComingUp.Item] = []
    /// The day column, wide enough for "Dec 25", scaled with the text size.
    @ScaledMetric(relativeTo: .callout) private var dayWidth: CGFloat = 44

    var body: some View {
        Group {
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    SidebarRule()
                    SidebarHeading(title: "Coming up")
                        .padding(.horizontal, 10)
                    ForEach(items) { item in
                        Button { open(item) } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(SidebarComingUp.dayLabel(item.day))
                                    .fontWeight(.semibold)
                                    // A darker accent: 13 pt text needs 4.5:1.
                                    .foregroundStyle(Garden.sidebarAccentText)
                                    .lineLimit(1)
                                    .frame(width: dayWidth, alignment: .leading)
                                Text(item.text)
                                    .foregroundStyle(Garden.ink)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                            .font(.scaled(.callout, mac: 13))
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(item.text)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .task { reload() }
        .onCalendarDayChange { reload() }
        .onReceive(NotificationCenter.default.publisher(for: .schoolDayDataDidChange)) { _ in reload() }
        .onReceive(
            NotificationCenter.default.publisher(for: .NSManagedObjectContextDidSave)
                .compactMap { @Sendable note -> Void? in
                    let touched = ManagedObjectChangeScope.touched(SidebarComingUp.watchedEntities, in: note.userInfo)
                    return touched.isEmpty ? nil : ()
                }
                .receive(on: DispatchQueue.main)
        ) { _ in reload() }
        // Imports and another running copy's saves, which the history
        // processor announces (the latter never arrive as a save here).
        .onReceive(
            NotificationCenter.default.publisher(for: .presentationDataDidChange)
                .compactMap { @Sendable note -> Void? in
                    let key = PersistentHistoryProcessor.changedEntityNamesKey
                    guard let changed = note.userInfo?[key] as? Set<String> else { return nil }
                    return changed.isDisjoint(with: SidebarComingUp.watchedEntities) ? nil : ()
                }
                .receive(on: DispatchQueue.main)
        ) { _ in reload() }
    }

    private func reload() {
        let next = SidebarComingUp.load(in: viewContext, roster: dependencies.roster)
        if next != items { items = next }
    }

    private func open(_ item: SidebarComingUp.Item) {
        switch item.target {
        case .student(let id):
            appRouter.requestOpenStudentDetail(id)
        case .schoolCalendar:
            appRouter.screenLanding = .settings(.schoolCalendar)
            selectSettings()
        }
    }
}
