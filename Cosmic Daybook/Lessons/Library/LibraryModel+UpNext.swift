// LibraryModel+UpNext.swift
// Coming up: this week's Up next lessons by subject, read as Today reads
// them (`UpNextLoader`, `UpNextEngine`) but never written. Only the Mac adds
// today's picks to the calendar, and only from Today (`UpNextWriter`); a
// device that doesn't write sees today as the calendar holds it, as Today
// does there.

import CoreData
import Foundation

extension LibraryModel {

    /// The enrolled children the counts are taken over (test students and
    /// those who left are out).
    func reloadRoster(in context: NSManagedObjectContext) {
        let students = DataQueryService(context: context).fetchAllStudents(excludeTest: true, excludeWithdrawn: true)
        let fresh = Dictionary(
            students.compactMap { student in student.id.map { ($0.uuidString, student.shortName) } },
            uniquingKeysWith: { first, _ in first }
        )
        if fresh != roster { roster = fresh }
        if rosterStudents.map(\.objectID) != students.map(\.objectID) { rosterStudents = students }
    }

    /// Reads the class and this week's Up next lessons. Writes nothing.
    func reloadUpNext(
        lessons: [CDLesson],
        in context: NSManagedObjectContext,
        now: Date = Date(),
        ledger: UpNextLedger = .synced,
        writesPicks: Bool = UpNextWriter.writesOnThisDevice,
        settings: UpNextSettings = UpNextSettingsStore.current
    ) {
        reloadRoster(in: context)
        var loaded = UpNextLoader(context: context, ledger: ledger).load(today: now, settings: settings)
        guard !loaded.input.children.isEmpty else {
            upNext = []
            nextByLesson = [:]
            return
        }
        if !writesPicks { loaded.input.todayWritten = true }
        let result = UpNextEngine.plan(loaded.input)
        let days = (loaded.isSchoolDay ? [result.today] : []) + result.preview

        var next: [String: NextPlace] = [:]
        var subjects: [String: UpNextSubject] = [:]
        for day in days {
            for pick in day.picks {
                var place = next[pick.lessonID]
                    ?? NextPlace(childIDs: [], day: day.day, isWholeClass: pick.isWholeClass)
                place.childIDs = Array(Set(place.childIDs).union(pick.children)).sorted()
                place.day = min(place.day, day.day)
                next[pick.lessonID] = place
                if subjects[pick.lessonID] == nil { subjects[pick.lessonID] = pick.subject }
            }
        }
        nextByLesson = next
        upNext = groups(
            subjects: subjects, input: loaded.input, settings: settings, lessons: lessons, context: context
        )
    }

    /// The week's lessons by subject, each subject's by day, then by name.
    private func groups(
        subjects: [String: UpNextSubject], input: UpNextInput, settings: UpNextSettings,
        lessons: [CDLesson], context: NSManagedObjectContext
    ) -> [UpNextGroup] {
        let wanted = Set(subjects.keys)
        let byID = Dictionary(
            lessons.compactMap { lesson in
                lesson.id.map(\.uuidString).flatMap { wanted.contains($0) ? ($0, lesson) : nil }
            },
            uniquingKeysWith: { first, _ in first }
        )
        let facts = Facts.read(for: Array(byID.values), roster: Set(roster.keys), in: context)
        return UpNextSubject.allCases.compactMap { subject in
            let entries = subjects.filter { $0.value == subject }.keys.compactMap { id -> UpNextEntry? in
                guard let lesson = byID[id], let place = nextByLesson[id] else { return nil }
                let strand = input.lessons[id]?.strand
                let order = strand.flatMap { input.strandLessons[$0] } ?? []
                let row = Row(
                    lesson: lesson, number: nil, hadCount: facts.had[id]?.count ?? 0,
                    nextFor: nextForNames(id), hasPages: lesson.id.map(facts.withPages.contains) ?? false,
                    isPlanned: facts.planned.contains(id)
                )
                return UpNextEntry(
                    row: row, subject: subject, strandName: strand?.sequence ?? lesson.sequence,
                    place: order.firstIndex(of: id).map { "\($0 + 1)/\(order.count)" },
                    day: place.day, isWhenReady: settings.mode(subject) == .whenReady
                )
            }
            .sorted { lhs, rhs in
                lhs.day != rhs.day ? lhs.day < rhs.day : lhs.row.lesson.name < rhs.row.lesson.name
            }
            return entries.isEmpty ? nil : UpNextGroup(subject: subject, entries: entries)
        }
    }

    /// The Up next or No pages yet list, chip applied.
    func upNextGroups(for source: LibrarySource, chip: LibraryChip?) -> [UpNextGroup] {
        upNext.compactMap { group in
            let entries = group.entries.filter { entry in
                (source != .noPages || !entry.row.hasPages)
                    && (chip?.keeps(hasPages: entry.row.hasPages, isPlanned: entry.row.isPlanned) ?? true)
            }
            return entries.isEmpty ? nil : UpNextGroup(subject: group.subject, entries: entries)
        }
    }
}
