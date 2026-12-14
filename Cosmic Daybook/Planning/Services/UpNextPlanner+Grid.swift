//
//  UpNextPlanner+Grid.swift
//  Cosmic Daybook
//
//  Morning or afternoon for each pick, the week grid and the children with no
//  strand to take a lesson from.
//

import Foundation

nonisolated extension UpNextPlanner {

    // MARK: Halves

    /// Plans with a time keep their half; the rest go to the emptier half,
    /// away from a co-teacher's block and never one child twice in a half.
    func assignHalves(_ day: inout UpNextDay) {
        let away = input.away[day.day] ?? [:]
        var inHalf: [UpNextHalf: Set<String>] = [.morning: [], .afternoon: []]
        var counts: [UpNextHalf: Int] = [.morning: 0, .afternoon: 0]
        let fixed = Set(input.plans.filter { $0.day == day.day && $0.half != nil }.map(\.id))
        for index in day.picks.indices where day.picks[index].planID.map(fixed.contains) == true {
            let half = day.picks[index].half
            inHalf[half, default: []].formUnion(day.picks[index].children)
            counts[half, default: 0] += 1
        }
        for index in day.picks.indices where day.picks[index].planID.map(fixed.contains) != true {
            let children = Set(day.picks[index].children)
            let preferred: UpNextHalf = (counts[.morning] ?? 0) <= (counts[.afternoon] ?? 0) ? .morning : .afternoon
            func fits(_ half: UpNextHalf) -> Bool {
                children.isDisjoint(with: away[half] ?? []) && children.isDisjoint(with: inHalf[half] ?? [])
            }
            var half = fits(preferred) ? preferred : (fits(preferred.other) ? preferred.other : preferred)
            // The other class's lesson is in the teacher's time with them.
            if let theirs = input.otherClass?.half[day.day], children.contains(where: adolescents.contains) {
                half = theirs
            }
            if !fits(half) {
                let clash = children.intersection((away[half] ?? []).union(inHalf[half] ?? []))
                for child in clash.sorted() {
                    day.picks[index].notes.append(
                        "\(names[child] ?? "One child") has something else in the \(half.title.lowercased())."
                            + " Pick a time that works for her."
                    )
                }
            }
            day.picks[index].half = half
            inHalf[half, default: []].formUnion(children)
            counts[half, default: 0] += 1
        }
        day.picks.sort { lhs, rhs in
            // Seconds last, so the day's time goes to everyone's first lesson.
            if lhs.isSecond != rhs.isSecond { return !lhs.isSecond }
            if lhs.half != rhs.half { return lhs.half == .morning }
            if lhs.isTarget != rhs.isTarget { return lhs.isTarget }
            return false
        }
    }

    // MARK: Grid

    func grid(today: UpNextDay) -> [String: [UpNextSubject: UpNextGridCell]] {
        let index = input.pastSchoolDays.count
        let window = Set(recentDays(endingAt: index))
        var grid: [String: [UpNextSubject: UpNextGridCell]] = [:]
        for child in input.children.map(\.id) {
            var row: [UpNextSubject: UpNextGridCell] = [:]
            for subject in UpNextSubject.allCases {
                let real = realSubjectDays(child: child, subject: subject).filter(window.contains)
                if !plans(child: child, subject: subject) {
                    row[subject] = .notPlanned
                } else if let given = real.max() {
                    row[subject] = .given(given)
                } else if mode(subject) == .wholeClass {
                    row[subject] = .wholeClass
                } else if today.picks.contains(where: { $0.subject == subject && $0.children.contains(child) }) {
                    row[subject] = .today
                } else if let unrecorded = input.unrecordedPlans.filter({
                    window.contains($0.day) && $0.children.contains(child) && self.subject(of: $0) == subject
                }).map(\.day).max() {
                    row[subject] = .notRecorded(unrecorded)
                } else if mode(subject) == .whenReady {
                    row[subject] = offered(child: child, subject: subject).isEmpty ? .nothingReady : .waiting
                } else if !isResting(child: child, subject: subject), !hasLiveStrand(child: child, subject: subject) {
                    row[subject] = .pickStrand
                } else {
                    row[subject] = .waiting
                }
            }
            grid[child] = row
        }
        return grid
    }

    /// Days she was really given a lesson in the subject (not simulated).
    func realSubjectDays(child: String, subject: UpNextSubject) -> [Date] {
        (input.given[child] ?? [:]).flatMap { lessonID, givenDays in
            subjectOfGiven(lessonID: lessonID, child: child) == subject ? givenDays : []
        }
    }

    /// subject → children with no strand left to take a lesson from, judged
    /// on what has really been given.
    func noStrand() -> [UpNextSubject: [String]] {
        var result: [UpNextSubject: [String]] = [:]
        for subject in UpNextSubject.allCases where mode(subject) == .inOrder {
            let children = input.children.filter { child in
                if isResting(child: child.id, subject: subject) || !plans(child: child.id, subject: subject) {
                    return false
                }
                let given = Set((input.given[child.id] ?? [:]).keys)
                return !strands(child: child.id, subject: subject).contains { strand in
                    (input.strandLessons[strand] ?? []).contains { !given.contains($0) }
                }
            }
            if !children.isEmpty { result[subject] = children.map(\.id) }
        }
        return result
    }
}
