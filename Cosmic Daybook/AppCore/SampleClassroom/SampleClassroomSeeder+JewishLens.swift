// SampleClassroomSeeder+JewishLens.swift
// The Sample Class's Jewish school add-on (plan "Jewish school add-on",
// step 9): a few of its lessons linked to this week's parsha, next week's
// and two chagim, and one adapted lesson after its album lesson, so Today's
// This week card, the sheet, the lesson page and the year map have
// something to show. Made once, in the sample store only; the lessons are
// whichever the real notebook's library mirrored in.

import CoreData
import Foundation

extension SampleClassroomSeeder {

    /// The adapted lesson's fixed id, so it is made once.
    static let sampleAdaptedLessonID = UUID(uuidString: "5A3F1E2D-0C4B-4E6A-9D7F-1A2B3C4D5E6F") ?? UUID()

    /// Links and the adapted lesson, when the sample store has no links yet.
    /// Each prepare also puts the adapted lesson back after its album lesson,
    /// since the mirror renumbers the album's strand.
    static func seedJewishLensIfNeeded(in context: NSManagedObjectContext, now: Date) throws {
        if let adapted = context.object(CDLesson.self, id: sampleAdaptedLessonID),
           let album = AdaptedLessons.base(of: adapted) {
            AdaptedLessons.place(adapted, after: album, in: context)
        }
        guard try context.count(for: CDFetchRequest(CDParshaConnection.self)) == 0 else { return }

        let thisWeek = JewishWeek(containing: now)
        let nextWeek = thisWeek.stepped(by: 1)
        let picks = [
            SampleLink(area: "Geography", key: thisWeek.parshaKey, note: "The land and the rivers of the journey"),
            SampleLink(area: "History", key: thisWeek.parshaKey, note: "Families and how they lived, then and now"),
            SampleLink(area: "Biology", key: nextWeek.parshaKey, note: "Plants and animals named in the reading"),
            SampleLink(area: "Art", key: "chanukah", note: "Light and the menorah"),
            SampleLink(area: "Language", key: "pesach", note: "Telling the story: sequence words")
        ]
        let lessons = context.safeFetch(CDFetchRequest(CDLesson.self))
            .filter { $0.isGivable && !AdaptedLessons.isAdapted($0) }
            .sorted { $0.sortIndex < $1.sortIndex }
        var firstLinked: CDLesson?
        for pick in picks {
            let inArea = { (lesson: CDLesson) in
                lesson.area.trimmed().caseInsensitiveCompare(pick.area) == .orderedSame
            }
            guard let key = pick.key, let lesson = lessons.first(where: inArea) else { continue }
            try ParshaConnectionService.link(lesson, to: key, note: pick.note, in: context)
            if firstLinked == nil { firstLinked = lesson }
        }
        guard let album = firstLinked, let key = thisWeek.parshaKey,
              context.object(CDLesson.self, id: sampleAdaptedLessonID) == nil else { return }
        let adapted = try AdaptedLessons.make(
            after: album, named: AdaptedLessons.suggestedName(for: album), in: context
        )
        adapted.id = sampleAdaptedLessonID
        try ParshaConnectionService.link(adapted, to: key, note: "Read alongside the parsha", in: context)
    }

    /// One link the Sample Class makes: the first lesson of an area, to a parsha or chag.
    private struct SampleLink {
        let area: String
        let key: String?
        let note: String
    }
}
