// UpNextOpenedLesson.swift
// What a click or tap on an Up next lesson opens (Danny, 2026-12-11: "I
// should be able to click on the lesson and get the details"): the lesson,
// its plan when it has one, and where the list put it. Taken from the row
// when it's opened, so the sheet stays put while the list's times move each
// minute. `UpNextLessonSheet` shows it.

import Foundation

nonisolated struct UpNextOpenedLesson: Identifiable, Hashable, Sendable {
    let lessonID: UUID
    /// The plan on the calendar; nil for a lesson Up next only previews.
    let planID: UUID?
    /// "Today ~9:15", "Monday ~9:45"; nil when it doesn't fit in the days ahead.
    let when: String?
    /// True for a lesson the list puts today: Start is for those.
    let isToday: Bool
    /// "Maya S, Theo R".
    let childNames: String

    /// The plan when there is one, else the lesson: the same lesson opened
    /// again a minute later is the same sheet.
    var id: String { (planID ?? lessonID).uuidString }

    init(lessonID: UUID, planID: UUID?, when: String?, isToday: Bool, childNames: String) {
        self.lessonID = lessonID
        self.planID = planID
        self.when = when
        self.isToday = isToday
        self.childNames = childNames
    }

    /// Nil when the row's lesson id isn't one (nothing to open).
    init?(row: UpNextRunningRow, dayName: (Int) -> String) {
        guard let lessonID = UUID(uuidString: row.lessonID) else { return nil }
        self.lessonID = lessonID
        planID = row.planID.flatMap(UUID.init(uuidString:))
        if let day = row.timed.dayIndex {
            when = "\(dayName(day)) \(UpNextRunningWords.time(of: row.timed))"
        } else {
            when = nil
        }
        isToday = row.timed.dayIndex == 0
        childNames = row.childNames
    }
}

/// Today's way into the lesson page: the lesson and its children's names.
struct TodayOpenedLesson: Identifiable {
    let lesson: UpNextOpenedLesson
    /// child id (upper-cased) → name.
    let names: [String: String]

    var id: String { lesson.id }
}
