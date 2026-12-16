//
//  UpNextPlanner+Coverage.swift
//  Cosmic Daybook
//
//  When a child isn't offered a subject or a strand. There is no wait
//  between lessons (the five-day window was taken out on 2026-12-11): she
//  has one lesson a day, a subject she already has that day isn't offered
//  again, a strand whose next lesson is planned for a later day waits for
//  it, and an adolescent alternates Math and Geometry.
//

import Foundation

nonisolated extension UpNextPlanner {

    // MARK: Recent days

    /// How many school days, ending today, the week grid looks back over.
    static let gridDays = 5

    /// The grid's days ending on the day at `index`.
    func recentDays(endingAt index: Int) -> ArraySlice<Date> {
        let start = max(0, index - Self.gridDays + 1)
        return days[start...index]
    }

    /// Whether she already has the subject on the day (a whole-class card
    /// counts), or, for an adolescent, it's the subject she had last and
    /// the other one has a lesson for her (they alternate Math and Geometry).
    func isCovered(child: String, subject: UpNextSubject, at index: Int) -> Bool {
        let date = days[index]
        // A second lesson the same day only in another subject, unless How it plans allows it.
        if input.settings.secondOtherSubject, (subjectDays[child]?[subject] ?? []).contains(date) { return true }
        return adolescents.contains(child) && hadLast(child: child, subject: subject, before: date)
            && (input.otherClass?.subjects ?? input.settings.adolescentSubjects).contains { other in
                other != subject && !(subjectDays[child]?[other] ?? []).contains(date)
                    && !isBarred(child: child, subject: other, on: date)
                    && !offered(child: child, subject: other).isEmpty
            }
    }

    /// Whether the subject is the one of her planned subjects she had most recently.
    func hadLast(child: String, subject: UpNextSubject, before date: Date) -> Bool {
        let mine = lastDay(subjectDays[child]?[subject], before: date)
        guard mine > .distantPast else { return false }
        return input.settings.adolescentSubjects.allSatisfy { other in
            other == subject || lastDay(subjectDays[child]?[other], before: date) < mine
        }
    }

    /// Whether the strand's next lesson for her is already planned for a
    /// later day: it offers nothing until that one is given, so the lessons
    /// stay in order around a target.
    func waitsOnPlan(child: String, strand: UpNextStrand) -> Bool {
        let had = had[child] ?? []
        guard let next = input.strandLessons[strand]?.first(where: { !had.contains($0) }) else { return false }
        return input.plans.contains { $0.lessonID == next && $0.children.contains(child) && $0.day > input.today }
            || input.plannedLater[child]?.contains(next) == true
    }

    /// Whether she has had every lesson it builds on (its prerequisites in
    /// the library, `CDLesson.prerequisiteLessonIDs`).
    func hasPrerequisites(child: String, lessonID: String) -> Bool {
        guard input.settings.usePrerequisites else { return true }
        let had = had[child] ?? []
        return (input.prerequisites[lessonID] ?? []).allSatisfy(had.contains)
    }
}
