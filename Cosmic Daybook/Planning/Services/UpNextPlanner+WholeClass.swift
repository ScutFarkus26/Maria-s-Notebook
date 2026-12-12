//
//  UpNextPlanner+WholeClass.swift
//  Cosmic Daybook
//
//  Whole class for now (plan "Library essentials", decision 2): a strand
//  switched to it (`CDStrand.wholeClassForNow`) has its next lesson planned
//  as one card for every child who hasn't had it, whatever her own strand in
//  the subject, before any other lesson that day (`UpNextPlanner.Rank`, so
//  another lesson doesn't take the subject from some of its children first).
//  The card is one lesson on the day and fills the
//  subject for its children (`record`), but takes no child's day, so she can
//  still have a lesson in another subject. A child who is away is left off
//  and has it another day; a child resting in the subject, off today's line
//  or already given the subject today is left off too. It is planned only in
//  a subject Up next plans (not one set to "Whole class", which it records
//  and doesn't plan), and only while one of its children is due in the
//  subject, so the rotation window spaces the class's lessons as it spaces
//  each child's.
//

import Foundation

nonisolated extension UpNextPlanner {

    /// Whether the lesson is in a strand switched to "Whole class for now".
    func isWholeClass(_ lessonID: String) -> Bool {
        input.lessons[lessonID].map { input.wholeClassStrands.contains($0.strand) } ?? false
    }

    /// The subject a whole-class strand fills: its area's, or Geography for History.
    func wholeClassSubject(_ strand: UpNextStrand) -> UpNextSubject? {
        UpNextSubject.strandSubject(forArea: strand.area)
    }

    /// lesson → the children a whole-class card for it would take: each
    /// whole-class strand's next lesson for every child, grouped by lesson,
    /// offered while at least one of them is due in the subject.
    func wholeClassGroups(at index: Int, settled: Set<String>) -> [String: [Candidate]] {
        let date = days[index]
        let isToday = date == input.today
        let skipped = isToday ? input.notToday : []
        var groups: [String: [Candidate]] = [:]
        var due = Set<String>()
        for strand in input.wholeClassStrands.sorted() {
            guard let subject = wholeClassSubject(strand), countsTowardDay(subject) else { continue }
            // The class's card is the upper children's; adolescents aren't on it.
            for child in input.children.map(\.id)
            where !skipped.contains(child) && !adolescents.contains(child) && !isResting(child: child, subject: subject)
                && !(subjectDays[child]?[subject] ?? []).contains(date) {
                guard let lessonID = nextLesson(child: child, strand: strand), !settled.contains(lessonID),
                      !(isToday && notReady(child: child, lessonID: lessonID, today: true, on: date))
                else { continue }
                let lastAny = (subjectDays[child] ?? [:]).values.map { lastDay($0, before: date) }.max()
                groups[lessonID, default: []].append(Candidate(
                    child: child, lessonID: lessonID, subject: subject,
                    firstForLesson: notReady(child: child, lessonID: lessonID, today: false, on: date),
                    lastAnyDay: lastAny ?? .distantPast,
                    lastSubjectDay: lastDay(subjectDays[child]?[subject], before: date)
                ))
                if !isCovered(child: child, subject: subject, at: index),
                   !isWaitingOnAnswer(child: child, subject: subject) {
                    due.insert(lessonID)
                }
            }
        }
        return groups.filter { due.contains($0.key) }
    }
}
