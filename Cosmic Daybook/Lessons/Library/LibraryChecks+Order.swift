//
//  LibraryChecks+Order.swift
//  Cosmic Daybook
//
//  Library check: album order, upcoming lessons with no pages, reading the store, and the plain-text report.
//

import CoreData
import Foundation

nonisolated extension LibraryChecks {

    // MARK: - Album order

    /// In each strand, the lessons linked to one album whose place in the
    /// strand disagrees with their page order in that album. The longest run
    /// that is already in page order stays; the others are listed. A lesson
    /// that shares a page with its neighbor is never out of place for it.
    static func albumOrder(_ lessons: [Item]) -> [Finding] {
        var findings: [Finding] = []
        let byStrand = Dictionary(grouping: lessons) { $0.strandKey }
        for key in byStrand.keys.sorted() {
            guard let strand = byStrand[key] else { continue }
            let inStrand = strand.sorted(by: inStrandOrder)
            let linked = Dictionary(grouping: inStrand.enumerated().compactMap { index, item -> (Int, Item)? in
                guard let album = item.albumID, !album.trimmed().isEmpty else { return nil }
                return (index + 1, item)
            }) { $0.1.albumID ?? "" }
            for album in linked.keys.sorted() {
                guard let entries = linked[album], entries.count > 1 else { continue }
                let keep = longestInOrder(entries.map(\.1.albumPage))
                let misplaced = entries.enumerated().filter { !keep.contains($0.offset) }.map(\.element)
                guard !misplaced.isEmpty else { continue }
                let first = entries[0].1
                findings.append(Finding(
                    summary: "\(first.place), against \(albumTitle(album)): \(misplaced.count) of "
                        + "\(entries.count) out of place",
                    lines: misplaced.map { position, item in
                        Line(
                            lessonID: item.id,
                            text: "\(item.displayName): number \(position) in the strand, "
                                + "page \(item.albumPage + 1) in the album"
                        )
                    }
                ))
            }
        }
        return findings
    }

    /// Indexes of a longest stretch of `pages` that never goes backward
    /// (the earliest such stretch when two are as long).
    static func longestInOrder(_ pages: [Int]) -> Set<Int> {
        guard !pages.isEmpty else { return [] }
        var length = Array(repeating: 1, count: pages.count)
        var before = Array(repeating: -1, count: pages.count)
        for index in pages.indices {
            for earlier in 0..<index where pages[earlier] <= pages[index] && length[earlier] + 1 > length[index] {
                length[index] = length[earlier] + 1
                before[index] = earlier
            }
        }
        var end = 0
        for index in pages.indices where length[index] > length[end] { end = index }
        var kept = Set<Int>()
        var cursor = end
        while cursor >= 0 {
            kept.insert(cursor)
            cursor = before[cursor]
        }
        return kept
    }

    /// "Math Part 1.pdf" is "Math Part 1" to the guide.
    static func albumTitle(_ albumID: String) -> String {
        let name = (albumID as NSString).lastPathComponent
        let stem = (name as NSString).deletingPathExtension
        return stem.isEmpty ? name : stem
    }

    // MARK: - Coming up with no pages

    static func upcomingNoPages(_ lessons: [Item]) -> [Finding] {
        var seen = Set<String>()
        return lessons.sorted(by: inLibraryOrder).compactMap { item in
            let key = item.id?.uuidString ?? "\(item.strandKey)|\(item.name)"
            guard seen.insert(key).inserted else { return nil }
            return Finding(summary: "\(item.displayName), in \(item.place)", lines: [item.line])
        }
    }

    // MARK: - From the store

    /// The checks over every lesson in `context`, with the upcoming plans read
    /// from it. Notes for the guide (`isTeacherNote`) aren't lessons and are
    /// left out, but the ones children's records point at are listed.
    /// Read-only.
    @MainActor static func report(
        in context: NSManagedObjectContext, today: Date = Date(), leaving excluded: (CDLesson) -> Bool = { _ in false }
    ) -> Report {
        let all = context.safeFetch(CDFetchRequest(CDLesson.self)).filter { !$0.isDeleted && !excluded($0) }
        let lessons = all.filter(\.isGivable)
        let notes = all.filter { $0.isTeacherNote && !$0.isRetired }
        let upcoming = upcomingLessonsWithoutPages(among: lessons, today: today, in: context)
        return run(
            lessons: lessons.map(Item.init), upcomingWithoutPages: upcoming.map(Item.init),
            notesWithRecords: notesWithRecords(among: notes, in: context)
        )
    }

    /// Days the "coming up" check looks ahead, in school days.
    static let upcomingSchoolDays = 7

    /// Lessons with a plan dated today through the 7th school day after it,
    /// not yet given, that have no pages by `LessonPlanDocument`.
    @MainActor static func upcomingLessonsWithoutPages(
        among lessons: [CDLesson], today: Date, in context: NSManagedObjectContext
    ) -> [CDLesson] {
        let start = AppCalendar.startOfDay(today)
        var lastDay = start
        for _ in 0..<upcomingSchoolDays {
            lastDay = SchoolCalendarService.shared.nextSchoolDaySync(after: lastDay, using: context)
        }
        let end = AppCalendar.dayStart(after: lastDay)
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(
            format: "stateRaw != %@ AND scheduledFor >= %@ AND scheduledFor < %@",
            LessonAssignmentState.presented.rawValue, start as NSDate, end as NSDate
        )
        let plannedIDs = Set(context.safeFetch(request).compactMap { UUID(uuidString: $0.lessonID) })
        guard !plannedIDs.isEmpty else { return [] }
        return lessons.filter { lesson in
            guard let id = lesson.id, plannedIDs.contains(id) else { return false }
            return LessonPlanDocument.attachment(for: lesson) == nil
        }
    }

    // MARK: - Plain text

    /// The report as lines of text, for `data_checks`. A check with nothing
    /// found says so in one line; one with findings gives its count, then each
    /// finding with its lessons, up to `limit` findings.
    static func lines(for section: Section, limit: Int = 200) -> [String] {
        guard !section.findings.isEmpty else { return ["\(section.title): none. \(section.allClear)"] }
        var out = ["\(section.title): \(section.count)."]
        for finding in section.findings.prefix(limit) {
            out.append("- \(finding.summary)")
            for line in finding.lines {
                let cited = line.lessonID.map { "[lesson id=\($0.uuidString)] " } ?? ""
                out.append("  - \(cited)\(line.text)")
            }
        }
        if section.count > limit { out.append("- and \(section.count - limit) more") }
        return out
    }
}
