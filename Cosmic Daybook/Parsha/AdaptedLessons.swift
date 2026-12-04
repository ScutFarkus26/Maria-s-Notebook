// AdaptedLessons.swift
// Danny's own lessons that build on an album lesson, such as "Migration
// through a Jewish lens" after Fundamental Needs (plan "Jewish school
// add-on", step 4). No new field: an adapted lesson is a Personal lesson of
// kind Adaptation (`sourceRaw`, `personalKindRaw`) whose `derivedFromLessonID`
// names the album lesson it builds on, filed in the same strand right after
// it. It is an ordinary lesson otherwise: pages, plans and records as any.
//
// `derivedFromLessonID` also forwards a merged-away lesson (`LessonRetirement`),
// which only ever applies to a retired lesson. A merge of the album lesson
// moves the link to the kept lesson (`LessonMergeService` repoints it); a
// merge of the adapted lesson itself into a twin is refused while it has the
// link, as for any lesson that draws on another.

import CoreData
import Foundation
import SwiftUI

enum AdaptedLessons {

    /// Whether `lesson` is one of Danny's adaptations of an album lesson.
    static func isAdapted(_ lesson: CDLesson) -> Bool {
        lesson.source == .personal && lesson.personalKind == .adaptation
    }

    /// The album lesson `lesson` builds on, if it is an adaptation with one.
    static func base(of lesson: CDLesson) -> CDLesson? {
        guard isAdapted(lesson), let base = lesson.derivedFromLesson, !base.isDeleted, !base.isRetired else {
            return nil
        }
        return base
    }

    /// "Adapted · Jewish lens" for a row: nil for any other lesson.
    static func mark(for lesson: CDLesson) -> String? {
        guard isAdapted(lesson) else { return nil }
        let linked = !ParshaConnectionService.connections(of: lesson).isEmpty
        return linked ? "Adapted · Jewish lens" : "Adapted"
    }

    /// The default name for a new adaptation of `album`.
    static func suggestedName(for album: CDLesson) -> String {
        "\(album.name.trimmed()) through a Jewish lens"
    }

    /// Makes an adaptation of `album` named `name`, filed in its strand right
    /// after it and after any adaptations already there. Nothing is saved.
    static func make(
        after album: CDLesson, named name: String, in context: NSManagedObjectContext
    ) throws -> CDLesson {
        let repository = LessonRepository(context: context)
        let lesson = try repository.createLesson(
            name: name.trimmed(), area: album.area, sequence: album.sequence, section: album.section,
            source: .personal, personalKind: .adaptation
        )
        lesson.derivedFromLessonID = album.id?.uuidString
        place(lesson, after: album, in: context)
        return lesson
    }

    /// Puts `lesson` right after `album` (and after adaptations of `album`
    /// that are already there), renumbers the strand and rebuilds the area's
    /// order.
    static func place(_ lesson: CDLesson, after album: CDLesson, in context: NSManagedObjectContext) {
        let request = CDFetchRequest(CDLesson.self)
        request.predicate = NSPredicate(format: "area ==[c] %@", album.area.trimmed())
        let areaLessons = context.safeFetch(request).filter { !$0.isDeleted }
        let label = album.sequence.trimmed().isEmpty ? LessonRepository.ungroupedSequenceLabel : album.sequence
        var strand = LessonRepository.lessonsInSequence(label, area: album.area, from: areaLessons)
            .filter { $0.objectID != lesson.objectID }
        guard var index = strand.firstIndex(where: { $0.objectID == album.objectID }) else { return }
        let albumID = album.id?.uuidString
        while index + 1 < strand.count, isAdapted(strand[index + 1]),
              strand[index + 1].derivedFromLessonID == albumID {
            index += 1
        }
        strand.insert(lesson, at: index + 1)
        LessonSequenceOrdering.renumber(strand)
        let all = areaLessons.contains(lesson) ? areaLessons : areaLessons + [lesson]
        LessonRepository.rebuildSortIndex(forArea: album.area, from: all)
    }
}

/// The small marks a library row carries with the add-on's lesson links on
/// (plan "Jewish school add-on", steps 3 and 4): "Adapted" for an adapted
/// lesson, and a star for a lesson linked to a parsha or a chag.
struct JewishLensMark: View {
    @ObservedObject var lesson: CDLesson

    var body: some View {
        if AdaptedLessons.isAdapted(lesson) {
            Text("Adapted")
                .font(AppTheme.ScaledFont.captionSmallSemibold)
                .foregroundStyle(Color.accentColor)
        }
        if (lesson.parshaConnections?.count ?? 0) > 0 {
            Image(systemName: "star.of.david")
                .font(AppTheme.ScaledFont.caption)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Linked to a parsha or chag")
        }
    }
}
