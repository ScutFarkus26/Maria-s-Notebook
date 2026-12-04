// ParshaYearMap.swift
// The Parsha year map's rows and cells (plan "Jewish school add-on", step 6;
// mockup board 6): the year's Shabbatot with their parsha down the side
// (chagim as rows of their own, Simchat Torah with V'Zot HaBerachah last),
// Danny's areas across, and in each cell the lessons linked to that week,
// each marked Given that week, Planned or Not planned.

import CoreData
import Foundation

struct ParshaYearMap {

    struct Cell: Identifiable {
        let lesson: CDLesson
        let standing: LinkStanding
        var id: NSManagedObjectID { lesson.objectID }
        var name: String { lesson.name + (AdaptedLessons.isAdapted(lesson) ? " (adapted)" : "") }
    }

    struct Row: Identifiable {
        let id: String
        /// "Miketz", "Chanukah", "Shabbat Pesach".
        let title: String
        /// "Dec 12".
        let date: String
        let isChag: Bool
        let isThisWeek: Bool
        /// Area → its cells.
        let cells: [String: [Cell]]
    }

    let areas: [String]
    let rows: [Row]

    /// The areas in the order the mockup and Danny's albums use; any other
    /// area with a link comes after, by name.
    static let preferredAreas = ["History", "Geography", "Biology", "Art", "Language"]

    /// Reads the cycle holding `today`.
    @MainActor
    static func load(today: Date = Date(), in context: NSManagedObjectContext) -> ParshaYearMap {
        let calendar = HebrewParshaService.gregorian
        let connections = ParshaConnectionService.allConnections(in: context)
        let lessonIDs = Set(connections.compactMap { $0.lesson?.id?.uuidString })
        let activity = ParshaLinkActivity(lessonIDs: lessonIDs, in: context)
        let thisWeek = JewishWeek(containing: today)
        let shortDate = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).month(.abbreviated).day()

        let linkedAreas = Set(connections.compactMap { $0.lesson?.area.trimmed() }.filter { !$0.isEmpty })
        let areas = preferredAreas + linkedAreas.subtracting(preferredAreas).sorted()

        let reader = CellReader(activity: activity, thisWeek: thisWeek)

        var dated: [(Date, Row)] = []
        let shabbatot = HebrewParshaService.parshaYearList(on: today)
        for entry in shabbatot {
            let week = JewishWeek(containing: entry.date)
            let isSimchatTorah = entry.parshaKey == HebrewParshaService.vzotHaberachahKey
            let title = entry.parshaKey.map(HebrewParshaService.displayName(forKey:))
                ?? entry.festivalName.map { "Shabbat \($0)" } ?? "Shabbat"
            let matching = entry.parshaKey.map { key in
                connections.filter { HebrewParshaService.tag($0.key, matches: key) }
            } ?? []
            dated.append((entry.date, Row(
                id: "shabbat-\(entry.date.timeIntervalSince1970)",
                title: isSimchatTorah ? "\(title) (Simchat Torah)" : title,
                date: entry.date.formatted(shortDate), isChag: entry.parshaKey == nil,
                isThisWeek: !isSimchatTorah && week == thisWeek,
                cells: reader.cells(for: matching, in: week)
            )))
        }
        if let first = shabbatot.first?.date, let last = shabbatot.last?.date {
            for occurrence in ChagCalendar.occurrences(from: first, through: last) {
                // Simchat Torah's reading already has its own row at the end.
                guard occurrence.chag.key != "simchat-torah" || occurrence.start < last else { continue }
                let week = JewishWeek(containing: occurrence.start)
                let matching = connections.filter { $0.key == occurrence.chag.key }
                dated.append((occurrence.start, Row(
                    id: "chag-\(occurrence.chag.key)-\(occurrence.start.timeIntervalSince1970)",
                    title: occurrence.chag.name, date: occurrence.start.formatted(shortDate), isChag: true,
                    isThisWeek: false, cells: reader.cells(for: matching, in: week)
                )))
            }
        }
        let rows = dated.sorted { $0.0 < $1.0 }.map(\.1)
        return ParshaYearMap(areas: areas, rows: rows)
    }

    /// Fills a row's cells from the links that belong to it.
    private struct CellReader {
        let activity: ParshaLinkActivity
        let thisWeek: JewishWeek

        func cells(for matching: [CDParshaConnection], in week: JewishWeek) -> [String: [Cell]] {
            var byArea: [String: [Cell]] = [:]
            var seen: Set<NSManagedObjectID> = []
            for connection in matching {
                guard let lesson = connection.lesson, let id = lesson.id?.uuidString,
                      seen.insert(lesson.objectID).inserted else { continue }
                let standing = activity.standing(of: id, in: week, countsInbox: week == thisWeek)
                byArea[lesson.area.trimmed(), default: []].append(Cell(lesson: lesson, standing: standing))
            }
            return byArea.mapValues { $0.sorted { $0.lesson.sortIndex < $1.lesson.sortIndex } }
        }
    }
}
