// ScheduleDayResolver+TwoInHalf.swift
// A child with two or more of the guide's lessons in one half of the day
// (Danny, 2026-12-13: "a child can't have two lessons in the same half of the
// day unless I ask for it"): the resolver's warning, also asked by
// schedule_presentation and reschedule_presentation. A whole-class lesson
// isn't one of a child's lessons in its half (Danny, 2026-12-16: "No, small
// groups still fit"), as in Up next's timing. Plain values; the
// Daybook Assistant compiles it with the resolver (iOS 18).

import Foundation

nonisolated extension ScheduleDayResolver {

    /// A child in two or more of `lessons` in one half of the day: one warning
    /// per child per half, naming every lesson she has then, in the half's
    /// order. Children `mayDoubleUp` lets have two that half (upper-cased
    /// IDs) aren't warned about. Lessons have no length here, so two in a
    /// half warn however far apart they are (Danny, 2026-12-13: "a child
    /// can't have two lessons in the same half of the day unless I ask for
    /// it"). The resolver, `schedule_presentation` and the planner's cards
    /// all ask this. A lesson for every child in `wholeClass` (the class's
    /// upper-cased IDs, `ScheduleLessonPlan.classLine`) doesn't count: a
    /// whole-class lesson leaves room for a small group that half.
    static func twoInHalfWarnings(
        _ lessons: [ScheduleLessonSnapshot], mayDoubleUp: [ScheduleDayHalf: Set<String>] = [:],
        wholeClass: Set<String> = []
    ) -> [ScheduleDay.Warning] {
        let ordered = lessons.sorted { (lhs: ScheduleLessonSnapshot, rhs: ScheduleLessonSnapshot) -> Bool in
            if lhs.half != rhs.half { return lhs.half < rhs.half }
            if lhs.order != rhs.order { return lhs.order < rhs.order }
            if lhs.minute != rhs.minute { return (lhs.minute ?? Int.max) < (rhs.minute ?? Int.max) }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        var byChild: [HalfChild: [ScheduleDay.HalfLessonMention]] = [:]
        var firstSeen: [HalfChild] = []
        var seenLessons = Set<UUID>()
        for lesson in ordered where seenLessons.insert(lesson.id).inserted {
            if isWholeClass(lesson, line: wholeClass) { continue }
            let mention = ScheduleDay.HalfLessonMention(id: lesson.id, title: lesson.title, minute: lesson.minute)
            // Sorted, so a lesson naming one child twice counts once and the order is steady.
            for child in Set(lesson.studentIDs.map { $0.uppercased() }).sorted() {
                if mayDoubleUp[lesson.half]?.contains(child) == true { continue }
                let key = HalfChild(child: child, half: lesson.half)
                if byChild[key] == nil { firstSeen.append(key) }
                byChild[key, default: []].append(mention)
            }
        }
        var warnings: [ScheduleDay.Warning] = []
        for key in firstSeen {
            guard let mentions = byChild[key], mentions.count >= 2 else { continue }
            warnings.append(.childTwoInHalf(studentID: key.child, half: key.half, lessons: mentions))
        }
        return warnings
    }

    /// Whether `lesson` is for every child in `line` (upper-cased IDs); never
    /// for an empty line.
    static func isWholeClass(_ lesson: ScheduleLessonSnapshot, line: Set<String>) -> Bool {
        !line.isEmpty && line.isSubset(of: Set(lesson.studentIDs.map { $0.uppercased() }))
    }

    fileprivate struct HalfChild: Hashable {
        let child: String
        let half: ScheduleDayHalf
    }
}
