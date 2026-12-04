// LibraryModel+Content.swift
// A strand's list (its notes pinned on top, then its lessons numbered under
// their section headings) and the standing of the lesson open on the right.
//
// Numbers count lessons only: a note for you has no number, no "had" count
// and no Give button (board 7). They run in the order the rows are drawn,
// section by section, so "3 of 3" and the ‹ › steps agree with the list.

import CoreData
import Foundation

extension LibraryModel {

    // MARK: - Loading the middle column

    /// Loads the list for `source` from `lessons` (every lesson in memory):
    /// one fetch of its lessons with their files, one read of the record.
    /// Up next and No pages yet read `upNext` instead.
    func loadContent(for source: LibrarySource, lessons: [CDLesson], in context: NSManagedObjectContext) {
        self.source = source
        if case .openStrands = source {} else { interest = nil }
        switch source {
        case .upNext, .noPages:
            content = nil
        case .openStrands(let area):
            content = nil
            loadInterest(area: area, lessons: lessons, in: context)
        case .areaNotes(let area):
            let live = lessons.filter { !$0.isDeleted && !$0.isRetired }
            let areaLessons = live.filter { LessonRepository.sameFiling($0.area, area) }
            let notes = Self.filing(ofArea: area, lessons: areaLessons).areaNotes
            let facts = Facts.read(for: notes, roster: Set(roster.keys), in: context)
            content = Content(
                source: source, title: "Introduction and notes",
                notes: notes.map { row(for: $0, number: nil, facts: facts) }, bands: []
            )
        case .strand(let area, let name):
            let split = Self.strandSplit(area: area, name: name, from: lessons)
            let facts = Facts.read(for: split.notes + split.lessons, roster: Set(roster.keys), in: context)
            let bands = Self.numberedBands(split.lessons).enumerated().map { index, band in
                Band(index: index, name: band.name, rows: band.lessons.map {
                    row(for: $0.lesson, number: $0.number, facts: facts)
                })
            }
            // Lessons that share one file are one step (Step 6): the count line says so.
            let steps = StrandInterest.steps(split.lessons.compactMap { lesson in
                lesson.id.map {
                    StrandInterest.Lesson(id: $0.uuidString, name: lesson.name, isStory: false, pages: facts.pages[$0])
                }
            })
            content = Content(
                source: source, title: Self.strandTitle(name),
                notes: split.notes.map { row(for: $0, number: nil, facts: facts) }, bands: bands,
                isWholeClass: Self.isWholeClass(split.lessons, in: context),
                stepCount: steps.count
            )
        }
    }

    private func row(for lesson: CDLesson, number: Int?, facts: Facts) -> Row {
        let id = lesson.id?.uuidString ?? ""
        return Row(
            lesson: lesson, number: number,
            hadCount: lesson.isTeacherNote ? 0 : facts.had[id]?.count ?? 0,
            nextFor: lesson.isTeacherNote ? [] : nextForNames(id),
            hasPages: lesson.id.map(facts.withPages.contains) ?? false,
            isPlanned: !lesson.isTeacherNote && facts.planned.contains(id)
        )
    }

    /// Children whose Up next pick `lessonID` is this week, by name.
    func nextForNames(_ lessonID: String) -> [String] {
        (nextByLesson[lessonID]?.childIDs ?? []).compactMap { roster[$0] }.sorted()
    }

    // MARK: - A strand's lessons

    /// A strand's notes (those that open it) and its lessons, in taught
    /// order. An unfiled or "Introduction" strand's notes belong to the
    /// album, so they aren't repeated here.
    static func strandSplit(
        area: String, name: String, from lessons: [CDLesson]
    ) -> (notes: [CDLesson], lessons: [CDLesson]) {
        let live = lessons.filter { !$0.isDeleted && !$0.isRetired }
        let label = name.trimmed().isEmpty ? LessonRepository.ungroupedSequenceLabel : name
        let all = LessonRepository.lessonsInSequence(label, area: area, from: live)
        let notesOpenAlbum = name.trimmed().isEmpty || isIntroductionStrand(name)
        return (notesOpenAlbum ? [] : all.filter(\.isTeacherNote), all.filter { !$0.isTeacherNote })
    }

    /// One section band of numbered lessons.
    struct NumberedBand {
        let name: String
        let lessons: [(lesson: CDLesson, number: Int)]
    }

    /// `lessons` (one strand, notes left out) in section bands
    /// (`LessonSectionGrouping`), numbered 1… in the order drawn.
    static func numberedBands(_ lessons: [CDLesson]) -> [NumberedBand] {
        var number = 0
        return LessonSectionGrouping.bands(for: lessons).map { band in
            NumberedBand(name: band.name, lessons: band.lessons.map { lesson in
                number += 1
                return (lesson, number)
            })
        }
    }

    /// Whether the strand the lessons are filed under is switched to Whole
    /// class for now.
    private static func isWholeClass(_ lessons: [CDLesson], in context: NSManagedObjectContext) -> Bool {
        guard let strandID = lessons.lazy.compactMap(\.strandID).first else { return false }
        return StrandService.strand(id: strandID, in: context)?.wholeClassForNow ?? false
    }

    // MARK: - What a list reads once

    /// Which lessons have pages, who has had each, and which are planned:
    /// read once for a list, never per row drawn.
    struct Facts {
        var withPages: Set<UUID> = []
        /// lesson id → its pages, as a file identity (`StrandInterest.Pages`).
        var pages: [UUID: StrandInterest.Pages] = [:]
        /// lesson id → children with a presentation on record.
        var had: [String: Set<String>] = [:]
        /// lesson id → children on record, with their last day.
        var hadDays: [String: [String: Date?]] = [:]
        var planned: Set<String> = []

        static func read(for lessons: [CDLesson], roster: Set<String>, in context: NSManagedObjectContext) -> Facts {
            let ids = lessons.compactMap(\.id)
            guard !ids.isEmpty else { return Facts() }
            // One fetch that brings every lesson's files along, so the pages
            // rule doesn't fault them in one lesson at a time.
            let request = CDFetchRequest(CDLesson.self)
            request.predicate = NSPredicate(format: "id IN %@", ids)
            request.relationshipKeyPathsForPrefetching = ["attachments"]
            _ = context.safeFetch(request)

            let index = PresentationRecordIndex(
                lessonIDs: Set(ids.map(\.uuidString)), students: roster.isEmpty ? nil : roster, in: context
            )
            var facts = Facts()
            for lesson in lessons {
                if let id = lesson.id, let pages = LibraryModel.pages(of: lesson) { facts.pages[id] = pages }
            }
            facts.withPages = Set(facts.pages.keys)
            for id in ids.map(\.uuidString) {
                let given = index.givenByLesson[id] ?? [:]
                facts.had[id] = Set(given.keys)
                facts.hadDays[id] = given.mapValues { $0.days.last }
                if !(index.openPlanByLesson[id] ?? []).isEmpty { facts.planned.insert(id) }
            }
            return facts
        }
    }

    // MARK: - The open lesson

    /// One child who has had the lesson.
    struct HadChild: Hashable, Identifiable {
        let name: String
        let lastDay: Date?
        var id: String { name }
    }

    /// Where the open lesson sits and who it is for: the right column's path
    /// line, ‹ › steps, Next for line and folded Who has had it.
    struct Standing: Hashable {
        let lessonID: UUID
        let area: String
        let strandName: String
        /// Its number among the strand's lessons; nil for a note for you.
        let position: Int?
        let count: Int
        let previous: CDLesson?
        let next: CDLesson?
        /// The strand's notes, for "Read first".
        let readFirst: [CDLesson]
        let nextFor: [String]
        let nextDay: Date?
        let had: [HadChild]
        /// Children in the class who have neither had it nor have it next.
        let notYetCount: Int

        /// "Geometry › Lines".
        var path: String { "\(area) › \(LibraryModel.strandTitle(strandName))" }
        /// "3 of 3", for a lesson.
        var place: String? { position.map { "\($0) of \(count)" } }
    }

    /// The lesson's standing, read from `lessons` in memory and one read of
    /// the record for it.
    func standing(of lesson: CDLesson, lessons: [CDLesson], in context: NSManagedObjectContext) -> Standing? {
        guard let lessonID = lesson.id else { return nil }
        let area = lesson.area.trimmed()
        let strandName = lesson.sequence.trimmed()
        let split = Self.strandSplit(area: area, name: strandName, from: lessons)
        let ordered = Self.numberedBands(split.lessons).flatMap { $0.lessons.map(\.lesson) }
        let index = ordered.firstIndex { $0.objectID == lesson.objectID }
        let facts = Facts.read(for: [lesson], roster: Set(roster.keys), in: context)
        let id = lessonID.uuidString
        let hadIDs = facts.had[id] ?? []
        let nextIDs = Set(nextByLesson[id]?.childIDs ?? []).intersection(roster.keys)
        let had = (facts.hadDays[id] ?? [:]).compactMap { child, day in
            roster[child].map { HadChild(name: $0, lastDay: day) }
        }.sorted { $0.name < $1.name }
        return Standing(
            lessonID: lessonID, area: area, strandName: strandName,
            position: index.map { $0 + 1 }, count: ordered.count,
            previous: index.flatMap { $0 > 0 ? ordered[$0 - 1] : nil },
            next: index.flatMap { $0 + 1 < ordered.count ? ordered[$0 + 1] : nil },
            readFirst: lesson.isTeacherNote ? [] : split.notes,
            nextFor: lesson.isTeacherNote ? [] : nextForNames(id),
            nextDay: nextByLesson[id]?.day,
            had: lesson.isTeacherNote ? [] : had,
            notYetCount: lesson.isTeacherNote ? 0 : max(0, roster.count - hadIDs.union(nextIDs).count)
        )
    }
}
