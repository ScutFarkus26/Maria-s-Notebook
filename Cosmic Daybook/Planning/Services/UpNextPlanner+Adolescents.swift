//
//  UpNextPlanner+Adolescents.swift
//  Cosmic Daybook
//
//  The other class on the line. With the Merged classes add-on on
//  (`input.otherClass`, plan "Merged classes add-on"): their subjects only,
//  picked only on a day with one of the teacher's times with them, in small
//  groups of about the add-on's size, as many as the time holds, after the
//  lessons already planned for them that day. Never grouped with an upper
//  child, except one the add-on lists as joining sometimes who is due for
//  the same lesson. Without it (the parity scenarios), the older rule: Math
//  and Geometry, on a day the guide has his turn in the adolescent room.
//  Either way they are left out of whole-class cards and of the hold rule
//  both ways (`decide`, `childrenBehind`).
//

import Foundation

nonisolated extension UpNextPlanner {

    /// Whether Up next plans the subject for her: every subject for an upper
    /// child, the other class's subjects for one of them.
    func plans(child: String, subject: UpNextSubject) -> Bool {
        guard adolescents.contains(child) else { return true }
        return (input.otherClass?.subjects ?? input.settings.adolescentSubjects).contains(subject)
    }

    /// Whether she can be picked on the day: one of the other class only on
    /// a day with the teacher's time with them.
    func isOnLine(child: String, on date: Date) -> Bool {
        guard adolescents.contains(child) else { return true }
        if let other = input.otherClass { return other.capacity[date] != nil }
        return input.adolescentTurnDays.contains(date)
    }

    /// The other class's lessons on the day, before anyone else's: the
    /// teacher's time with them holds `capacity` small groups; the lessons
    /// already planned for them that day take theirs first, then their best
    /// next lessons fill the rest, each split into groups of about the
    /// add-on's size. Adds every one of them to `busy`, so the upper rounds
    /// never take one in.
    mutating func planOtherClass(at index: Int, busy: inout Set<String>, settled: Set<String>, day: inout UpNextDay) {
        guard let other = input.otherClass else { return }
        defer { busy.formUnion(adolescents) }
        let date = days[index]
        guard let capacity = other.capacity[date] else { return }
        let theirPlans = input.otherClassPlans.filter { $0.day == date }
        for plan in theirPlans { busy.formUnion(plan.children) }
        let planned = day.picks.filter { $0.children.contains(where: adolescents.contains) }.count
        var remaining = capacity - planned - theirPlans.count
        let missing = input.absent[date] ?? []
        var sizing = MergedClassesSettings()
        sizing.groupSize = other.groupSize
        // Their own settled lessons: an upper child due for the same lesson
        // still has it in the upper rounds.
        var theirSettled = settled
        while remaining > 0 {
            let groups = candidateGroups(at: index, busy: busy, settled: theirSettled)
                .filter { !isWholeClass($0.key) }
                .compactMapValues { members -> [Candidate]? in
                    let kept = members.filter { member in
                        !missing.contains(member.child)
                            && (adolescents.contains(member.child)
                                || other.joinsSometimes.contains(member.child.uppercased()))
                    }
                    return kept.contains { adolescents.contains($0.child) } ? kept : nil
                }
            guard let (lessonID, members) = groups.min(by: { otherClassComesFirst($0, $1) }) else { break }
            theirSettled.insert(lessonID)
            let others = members.filter { adolescents.contains($0.child) }
            let joiners = members.filter { !adolescents.contains($0.child) }
            for group in sizing.groups(others, joiners: joiners, limit: remaining) {
                add(group, lessonID: lessonID, second: false, busy: &busy, day: &day, why: Self.otherClassWhy)
                remaining -= 1
            }
        }
    }

    static let otherClassWhy = "In your time with them, as a small group."

    /// Which of the other class's lessons goes first: one a child is first
    /// in line for, then the one most of them are due for, then the one
    /// waiting longest, then by id so every device agrees.
    func otherClassComesFirst(
        _ lhs: (key: String, value: [Candidate]), _ rhs: (key: String, value: [Candidate])
    ) -> Bool {
        let first = (lhs.value.contains(where: \.firstForLesson), rhs.value.contains(where: \.firstForLesson))
        if first.0 != first.1 { return first.0 }
        let count = (lhs.value.filter { adolescents.contains($0.child) }.count,
                     rhs.value.filter { adolescents.contains($0.child) }.count)
        if count.0 != count.1 { return count.0 > count.1 }
        let waited = (lhs.value.map(\.lastSubjectDay).min() ?? .distantPast,
                      rhs.value.map(\.lastSubjectDay).min() ?? .distantPast)
        if waited.0 != waited.1 { return waited.0 < waited.1 }
        return lhs.key < rhs.key
    }
}
