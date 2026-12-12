//
//  UpNextPlanner+Rules.swift
//  Cosmic Daybook
//
//  The Up next group rules: who is behind, who is still coming, the card's
//  suggestion lines, and recording a pick as given for the days after it.
//

import Foundation

nonisolated extension UpNextPlanner {

    // MARK: Group rules

    /// Children in the same strand whose next lesson is one or two before
    /// this one. Adolescents aren't counted: they come only on turn days, so
    /// waiting for one would hold a child for days.
    func childrenBehind(lessonID: String, besides: Set<String>, within steps: ClosedRange<Int>) -> [String] {
        guard let lesson = input.lessons[lessonID], let position = positions[lessonID] else { return [] }
        return input.children.map(\.id).filter { child in
            guard !besides.contains(child), !adolescents.contains(child),
                  subject(in: lesson.strand, child: child) != nil,
                  let next = nextLesson(child: child, strand: lesson.strand, asOfDayStart: true),
                  let nextPosition = positions[next] else { return false }
            return steps.contains(position - nextPosition)
        }
    }

    func someoneBehind(lessonID: String, besides: Set<String>) -> Bool {
        !childrenBehind(lessonID: lessonID, besides: besides, within: 1...2).isEmpty
    }

    /// Whether anyone else still has this lesson ahead of her in her strand.
    func someoneStillComing(lessonID: String, besides: Set<String>) -> Bool {
        guard let lesson = input.lessons[lessonID] else { return false }
        return input.children.map(\.id).contains { child in
            !besides.contains(child) && !(had[child] ?? []).contains(lessonID)
                && subject(in: lesson.strand, child: child) != nil
        }
    }

    /// The subject whose current strand for her is `strand`, if any.
    func subject(in strand: UpNextStrand, child: String) -> UpNextSubject? {
        input.currentStrands[child]?.first { $0.value.contains(strand) }?.key
    }

    /// Lessons given today become today's done cards: their children are
    /// taken for the day and the lesson counts toward the limit, so a redraw
    /// after a Given never refills the slot.
    mutating func addGivenToday(_ day: inout UpNextDay, busy: inout Set<String>) {
        var byLesson: [String: [String]] = [:]
        for (child, lessons) in input.given {
            for (lessonID, givenDays) in lessons where givenDays.contains(day.day) && input.lessons[lessonID] != nil {
                byLesson[lessonID, default: []].append(child)
            }
        }
        for (lessonID, children) in byLesson.sorted(by: { $0.key < $1.key }) {
            let sorted = children.sorted()
            guard let subject = subjectOfGiven(lessonID: lessonID, child: sorted[0]) else { continue }
            let plan = input.plans.first { $0.lessonID == lessonID && $0.day == day.day }
            let wholeClass = isWholeClass(lessonID)
            day.picks.append(UpNextPick(
                lessonID: lessonID, subject: subject, children: sorted, half: plan?.half ?? .morning,
                isTarget: plan?.isTarget ?? false, isGiven: true, isWholeClass: wholeClass
            ))
            if countsTowardDay(subject) { busy.formUnion(sorted) }
        }
    }

    func schoolDays(from start: Date, to end: Date) -> Int {
        guard let from = dayIndex[start], let to = dayIndex[end] else { return Int.max }
        return to - from
    }

    func suggestions(for pick: UpNextPick, lesson: UpNextLesson?, busy: Set<String>) -> [String] {
        guard let lesson, !pick.isWholeClass, !pick.subject.isBigGroup,
              pick.children.count < input.settings.largestGroup else { return [] }
        let behind = childrenBehind(lessonID: pick.lessonID, besides: Set(pick.children), within: 1...1)
        guard let first = behind.first else { return [] }
        let name = names[first] ?? "One child"
        return ["\(name) is one step behind in \(lesson.strand.sequence). Hold this a day so she can join?"]
    }

    mutating func record(children: [String], lessonID: String, subject: UpNextSubject, on day: Date) {
        for child in children {
            had[child, default: []].insert(lessonID)
            subjectDays[child, default: [:]][subject, default: []].append(day)
            if let strand = input.lessons[lessonID]?.strand {
                strandDays[child, default: [:]][strand, default: []].append(day)
            }
        }
    }
}
