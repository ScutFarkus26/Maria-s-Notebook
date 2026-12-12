//
//  UpNextEngine.swift
//  Cosmic Daybook
//
//  Picks each school day's lessons for the Up next line (trial; rules in
//  docs/Plans/Plan - Up next lesson line.md › Rules).
//
//  For today and each later school day of the preview, in order:
//  1. Plans already on the calendar for the day go first (Danny's targets,
//     and the picks Up next wrote this morning). Their children are taken for
//     the day, and the subject they count as is covered.
//  2. Every other child who is due in a subject (none in it over the last
//     `windowDays` school days, and none planned for it soon) offers the next
//     lesson of her current strand in it.
//  3. Lessons, not children, are picked: the one covering the most children
//     first, after any child first in line (Not ready) or still waiting from an
//     earlier day. A lone child with someone one or two lessons behind is held
//     for up to `waitForGroupDays`; a group missing a big share of its children
//     moves a day, at most `postpones` times; a group is at most
//     `largestGroup`. A strand switched to Whole class for now gives its
//     next lesson as one card to every child who hasn't had it, picked
//     before any other lesson: it is one lesson on the day and fills the
//     subject for them, takes no child's day, and a child who is away has it
//     another day.
//  Adolescents are on the line in Math and Geometry only, and are picked
//  only on a day the guide has his turn in the adolescent room
//  (`adolescentTurnDays`); a lone one is never held for a group.
//  4. Until no due child is left (each child has one lesson a day). There is
//     no count limit (Danny, 2026-12-11: "time should be the only limit"):
//     the running list's timing decides what fits before clean-up, the
//     morning write adds only those (`UpNextTodayModel+Time`), and the rest
//     come up again the next school day.
//  Each day's picks then count as given for the days after it, so the
//  preview follows on from today. Nothing here writes; it is all values.
//

import Foundation

nonisolated enum UpNextEngine {

    static func plan(_ input: UpNextInput) -> UpNextResult {
        var planner = UpNextPlanner(input: input)
        let todayIndex = input.pastSchoolDays.count
        var today = planner.planDay(at: todayIndex, isToday: true)
        planner.assignHalves(&today)
        let grid = planner.grid(today: today)

        var preview: [UpNextDay] = []
        for offset in input.upcomingSchoolDays.indices {
            var day = planner.planDay(at: todayIndex + 1 + offset, isToday: false)
            planner.assignHalves(&day)
            preview.append(day)
        }
        var result = UpNextResult(
            today: today, preview: preview, grid: grid, noStrand: planner.noStrand(), flags: planner.flags
        )
        fillPreviewCells(&result, todayChildren: Set(today.picks.flatMap(\.children)))
        return result
    }

    /// A grid cell still waiting becomes the first preview day that reaches it.
    private static func fillPreviewCells(_ result: inout UpNextResult, todayChildren: Set<String>) {
        for day in result.preview {
            for pick in day.picks {
                for child in pick.children where result.grid[child]?[pick.subject] == .waiting {
                    result.grid[child]?[pick.subject] = .preview(day.day)
                }
            }
        }
    }

    /// "lesson|child,child" for a group, as `UpNextInput.postponed` keys it.
    static func groupKey(lessonID: String, children: [String]) -> String {
        "\(lessonID)|\(children.sorted().joined(separator: ","))"
    }

    /// "child|lesson", as `UpNextInput.heldSince` keys it.
    static func holdKey(childID: String, lessonID: String) -> String {
        "\(childID)|\(lessonID)"
    }
}

// MARK: - The planner

nonisolated struct UpNextPlanner {

    struct Candidate {
        let child: String
        let lessonID: String
        let subject: UpNextSubject
        /// First in line for this lesson (marked Not ready on it before).
        let firstForLesson: Bool
        /// The last day she had any lesson in the line; distantPast for none.
        let lastAnyDay: Date
        /// The last day she had a lesson in this subject.
        let lastSubjectDay: Date
    }

    let input: UpNextInput
    let days: [Date]
    let dayIndex: [Date: Int]
    let names: [String: String]
    /// Lesson → its 0-based place in its strand.
    let positions: [String: Int]
    /// The adolescents on the line.
    let adolescents: Set<String>

    /// child → subject → the days she had a lesson in it (real and simulated).
    var subjectDays: [String: [UpNextSubject: [Date]]] = [:]
    /// child → lessons she has had (real and simulated).
    var had: [String: Set<String>] = [:]
    /// `had` as the current day began: who is behind is judged on it, so a
    /// pick earlier in the same day never changes it.
    var dayStartHad: [String: Set<String>] = [:]
    var heldSince: [String: Date]
    var postponed: [String: [Date]]
    var flags: [UpNextFlag] = []

    init(input: UpNextInput) {
        self.input = input
        days = input.pastSchoolDays + [input.today] + input.upcomingSchoolDays
        var index: [Date: Int] = [:]
        for (offset, day) in days.enumerated() where index[day] == nil { index[day] = offset }
        dayIndex = index
        names = Dictionary(input.children.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        var positions: [String: Int] = [:]
        for ids in input.strandLessons.values {
            for (offset, id) in ids.enumerated() { positions[id] = offset }
        }
        self.positions = positions
        adolescents = Set(input.children.filter(\.isAdolescent).map(\.id))
        heldSince = input.heldSince
        postponed = input.postponed

        for (child, lessons) in input.given {
            had[child, default: []].formUnion(lessons.keys)
            for (lessonID, givenDays) in lessons {
                guard let subject = subjectOfGiven(lessonID: lessonID, child: child) else { continue }
                subjectDays[child, default: [:]][subject, default: []].append(contentsOf: givenDays)
            }
        }
        for child in input.children {
            for (lessonID, marks) in input.notReady[child.id] ?? [:]
            where Set(marks).count >= input.settings.notReadyFlag && !(had[child.id] ?? []).contains(lessonID) {
                flags.append(UpNextFlag(kind: .notReadyAgain, childID: child.id, lessonID: lessonID))
            }
        }
    }

    // MARK: Subjects

    /// The subject a given lesson counted as for her: its area's, or for a
    /// History lesson Biology when History is her Biology strand, else Geography.
    func subjectOfGiven(lessonID: String, child: String) -> UpNextSubject? {
        guard let lesson = input.lessons[lessonID] else { return nil }
        if let subject = lesson.subject { return subject }
        guard UpNextSubject.isHistory(lesson.strand.area) else { return nil }
        return strands(child: child, subject: .biology).contains(lesson.strand) ? .biology : .geography
    }

    func subject(of plan: UpNextPlan) -> UpNextSubject? {
        if let countsAs = plan.countsAs { return countsAs }
        guard let lesson = input.lessons[plan.lessonID] else { return nil }
        return lesson.subject ?? (UpNextSubject.isHistory(lesson.strand.area) ? .geography : nil)
    }

    // MARK: Windows

    /// The days of the rotation window ending on the day at `index`.
    func window(endingAt index: Int) -> ArraySlice<Date> {
        let start = max(0, index - input.settings.windowDays + 1)
        return days[start...index]
    }

    func isCovered(child: String, subject: UpNextSubject, at index: Int) -> Bool {
        let window = Set(self.window(endingAt: index))
        if (subjectDays[child]?[subject] ?? []).contains(where: window.contains) { return true }
        // A plan for it later in the window covers it now: the week re-plans
        // around a target rather than doubling it.
        let last = min(days.count - 1, index + input.settings.windowDays - 1)
        guard index < last else { return false }
        let ahead = Set(days[(index + 1)...last])
        return input.plans.contains { plan in
            ahead.contains(plan.day) && plan.children.contains(child) && self.subject(of: plan) == subject
        }
    }

    func lastDay(_ dates: [Date]?, before day: Date) -> Date {
        (dates ?? []).filter { $0 < day }.max() ?? .distantPast
    }

    // MARK: Modes

    func mode(_ subject: UpNextSubject) -> UpNextMode { input.settings.mode(subject) }

    /// Whether a pick in the subject takes a place in the day: everything but
    /// "Whole class", which takes no child's day.
    func countsTowardDay(_ subject: UpNextSubject) -> Bool { mode(subject) != .wholeClass }

    /// The subject a lesson marked ready counts as: its area's, or
    /// Geography for a History lesson.
    func readySubject(_ lessonID: String) -> UpNextSubject? {
        guard let lesson = input.lessons[lessonID] else { return nil }
        return lesson.subject ?? (UpNextSubject.isHistory(lesson.strand.area) ? .geography : nil)
    }

    // MARK: Strands

    func strands(child: String, subject: UpNextSubject) -> [UpNextStrand] {
        if isResting(child: child, subject: subject) || mode(subject) != .inOrder { return [] }
        return input.currentStrands[child]?[subject] ?? []
    }

    func isResting(child: String, subject: UpNextSubject) -> Bool {
        input.resting[child]?.contains(subject) ?? false
    }

    /// Whether an earlier plan for her in the subject was never recorded:
    /// the subject waits until Danny answers it in the end-of-day sweep.
    func isWaitingOnAnswer(child: String, subject: UpNextSubject) -> Bool {
        input.unrecordedPlans.contains { plan in
            plan.children.contains(child) && self.subject(of: plan) == subject
                && !(had[child] ?? []).contains(plan.lessonID)
        }
    }

    /// Marked Not ready on the lesson today (off it for the day), or on an
    /// earlier day (first in line for it).
    func notReady(child: String, lessonID: String, today: Bool, on day: Date) -> Bool {
        let marks = input.notReady[child]?[lessonID] ?? []
        return today ? marks.contains(day) : marks.contains { $0 < day }
    }

    /// The next lesson in her strand she hasn't had, skipping any already on
    /// a later plan for her.
    func nextLesson(child: String, strand: UpNextStrand, asOfDayStart: Bool = false) -> String? {
        let planned = Set(input.plans.filter { $0.children.contains(child) }.map(\.lessonID))
        let had = (asOfDayStart ? dayStartHad[child] : self.had[child]) ?? []
        return input.strandLessons[strand]?.first { !had.contains($0) && !planned.contains($0) }
    }

    /// Whether she has a strand with something left in it for the subject.
    func hasLiveStrand(child: String, subject: UpNextSubject) -> Bool {
        let had = had[child] ?? []
        return strands(child: child, subject: subject).contains { strand in
            input.strandLessons[strand]?.contains { !had.contains($0) } ?? false
        }
    }

    // MARK: One day

    mutating func planDay(at index: Int, isToday: Bool) -> UpNextDay {
        let date = days[index]
        var day = UpNextDay(day: date)
        dayStartHad = had
        var busy = Set<String>()

        if isToday { addGivenToday(&day, busy: &busy) }
        for plan in input.plans where plan.day == date {
            guard let subject = subject(of: plan) else { continue }
            let wholeClass = isWholeClass(plan.lessonID)
            day.picks.append(UpNextPick(
                lessonID: plan.lessonID, subject: subject, children: plan.children, half: plan.half ?? .morning,
                isTarget: plan.isTarget, isWholeClass: wholeClass, planID: plan.id
            ))
            if countsTowardDay(subject), !wholeClass { busy.formUnion(plan.children) }
            record(children: plan.children, lessonID: plan.lessonID, subject: subject, on: date)
        }

        // Absent children count as missing from their group; Not today only
        // takes her out of today's line (candidateGroups).
        let missing = input.absent[date] ?? []
        if isToday, input.todayWritten { return day }
        var settled = Set(day.picks.map(\.lessonID))
        let previousDay = index > 0 ? days[index - 1] : .distantPast

        while true {
            let groups = candidateGroups(at: index, busy: busy, settled: settled)
            let ranked = groups.map { group in
                (lessonID: group.key, members: group.value, rank: rank(group.value, previousDay: previousDay))
            }
            guard let best = ranked.max(by: { $0.rank < $1.rank }) else { break }
            let lessonID = best.lessonID
            settled.insert(lessonID)
            guard let chosen = decide(lessonID: lessonID, members: best.members, missing: missing, at: index, day: &day)
            else { continue }

            let lesson = input.lessons[lessonID]
            var pick = UpNextPick(
                lessonID: lessonID, subject: chosen[0].subject, children: chosen.map(\.child),
                isWholeClass: isWholeClass(lessonID)
            )
            pick.notes = suggestions(for: pick, lesson: lesson, busy: busy)
            day.picks.append(pick)
            // A whole-class card fills the subject (`record`), not her day.
            if !pick.isWholeClass { busy.formUnion(pick.children) }
            record(children: pick.children, lessonID: lessonID, subject: pick.subject, on: date)
        }

        // Due, free and here, but not reached: first in line next time.
        let left = candidateGroups(at: index, busy: busy, settled: [])
            .filter { !isWholeClass($0.key) }
            .filter { !day.held.contains(UpNextEngine.holdKey(childID: $0.value[0].child, lessonID: $0.key)) }
            .flatMap(\.value).map(\.child).filter { !missing.contains($0) }
        day.firstInLineNext = Array(Set(left)).sorted { (names[$0] ?? $0) < (names[$1] ?? $1) }
        return day
    }

    /// Applies the hold, missing-child and group-size rules to the best
    /// group; nil when the lesson waits.
    mutating func decide(
        lessonID: String, members: [Candidate], missing: Set<String>, at index: Int, day: inout UpNextDay
    ) -> [Candidate]? {
        let date = days[index]
        let present = members.filter { !missing.contains($0.child) }
        let gone = members.filter { missing.contains($0.child) }
        guard !present.isEmpty else { return nil }
        // The whole class: everyone here, however many; whoever is away has it another day.
        if isWholeClass(lessonID) { return present }

        let inOrder = mode(members[0].subject) == .inOrder
        // A lone adolescent is never held: she would wait half a week.
        if inOrder, members.count == 1, let lone = present.first, !adolescents.contains(lone.child),
           someoneBehind(lessonID: lessonID, besides: [lone.child]) {
            let key = UpNextEngine.holdKey(childID: lone.child, lessonID: lessonID)
            let since = heldSince[key] ?? date
            if schoolDays(from: since, to: date) < input.settings.waitForGroupDays {
                heldSince[key] = since
                day.held.append(key)
                return nil
            }
        }

        if !gone.isEmpty {
            let key = UpNextEngine.groupKey(lessonID: lessonID, children: members.map(\.child))
            let bigShare = members.count >= 2 && gone.count * 2 >= members.count
            if bigShare, (postponed[key] ?? []).filter({ $0 < date }).count < input.settings.postpones {
                if !(postponed[key] ?? []).contains(date) { postponed[key, default: []].append(date) }
                day.postponed.append(key)
                return nil
            }
            let everyone = Set(members.map(\.child))
            for child in gone where inOrder && !someoneStillComing(lessonID: lessonID, besides: everyone) {
                let flag = UpNextFlag(kind: .oneOnOne, childID: child.child, lessonID: lessonID)
                if !flags.contains(flag) { flags.append(flag) }
            }
        }

        return Array(present.prefix(input.settings.largestGroup))
    }

    /// lesson → the children due for it, best first.
    func candidateGroups(at index: Int, busy: Set<String>, settled: Set<String>) -> [String: [Candidate]] {
        let date = days[index]
        var groups: [String: [Candidate]] = [:]
        let isToday = date == input.today
        let skipped = isToday ? input.notToday : []
        for child in input.children.map(\.id)
        where !busy.contains(child) && !skipped.contains(child) && isOnLine(child: child, on: date) {
            let lastAny = (subjectDays[child] ?? [:]).values.map { lastDay($0, before: date) }.max() ?? .distantPast
            for subject in UpNextSubject.allCases
            where countsTowardDay(subject) && plans(child: child, subject: subject)
                && !isCovered(child: child, subject: subject, at: index)
                && !isWaitingOnAnswer(child: child, subject: subject) {
                for lessonID in offered(child: child, subject: subject) {
                    guard !settled.contains(lessonID),
                          !(isToday && notReady(child: child, lessonID: lessonID, today: true, on: date))
                    else { continue }
                    groups[lessonID, default: []].append(Candidate(
                        child: child, lessonID: lessonID, subject: subject,
                        firstForLesson: notReady(child: child, lessonID: lessonID, today: false, on: date),
                        lastAnyDay: lastAny,
                        lastSubjectDay: lastDay(subjectDays[child]?[subject], before: date)
                    ))
                }
            }
        }
        for (lessonID, members) in wholeClassGroups(at: index, settled: settled) { groups[lessonID] = members }
        return groups.mapValues { $0.sorted(by: precedes) }
    }

    /// The lessons she could take in a subject: the next in each strand ("In
    /// order"), or those marked ready for her she hasn't had and that aren't
    /// already planned ("When ready").
    func offered(child: String, subject: UpNextSubject) -> [String] {
        switch mode(subject) {
        case .wholeClass:
            return []
        case .inOrder:
            return strands(child: child, subject: subject)
                .filter { !input.wholeClassStrands.contains($0) }
                .compactMap { nextLesson(child: child, strand: $0) }
        case .whenReady:
            let had = had[child] ?? []
            let planned = Set(input.plans.filter { $0.children.contains(child) }.map(\.lessonID))
            return (input.ready[child] ?? []).filter { lessonID in
                readySubject(lessonID) == subject && !had.contains(lessonID) && !planned.contains(lessonID)
                    && !isWholeClass(lessonID)
            }.sorted { (input.lessons[$0]?.name ?? $0) < (input.lessons[$1]?.name ?? $1) }
        }
    }

    /// Within a group: first in line, then the longest without any lesson,
    /// then the longest without this subject, then by name.
    func precedes(_ lhs: Candidate, _ rhs: Candidate) -> Bool {
        if lhs.firstForLesson != rhs.firstForLesson { return lhs.firstForLesson }
        if lhs.lastAnyDay != rhs.lastAnyDay { return lhs.lastAnyDay < rhs.lastAnyDay }
        if lhs.lastSubjectDay != rhs.lastSubjectDay { return lhs.lastSubjectDay < rhs.lastSubjectDay }
        return (names[lhs.child] ?? lhs.child) < (names[rhs.child] ?? rhs.child)
    }

    struct Rank: Comparable {
        /// 1 for a whole-class card, which goes first, before another
        /// lesson takes the subject from some of its children.
        let wholeClass: Int
        let firstInLine: Int
        let waited: Int
        let size: Int
        /// Negated wait, so the longer wait ranks higher.
        let oldest: TimeInterval
        /// Earlier subjects and names rank higher on a full tie.
        let order: [Int]

        static func < (lhs: Rank, rhs: Rank) -> Bool {
            let left = (lhs.wholeClass, lhs.firstInLine, lhs.waited, lhs.size, lhs.oldest)
            let right = (rhs.wholeClass, rhs.firstInLine, rhs.waited, rhs.size, rhs.oldest)
            if left != right { return left < right }
            return lhs.order.lexicographicallyPrecedes(rhs.order, by: >)
        }
    }

    /// A whole-class card first; then lessons covering children first in line,
    /// then children who had no lesson on the last school day, then the most
    /// children, then the longest wait.
    func rank(_ members: [Candidate], previousDay: Date) -> Rank {
        let lessonID = members[0].lessonID
        let name = input.lessons[lessonID]?.name ?? lessonID
        return Rank(
            wholeClass: isWholeClass(lessonID) ? 1 : 0,
            firstInLine: members.filter(\.firstForLesson).count,
            waited: members.filter { $0.lastAnyDay < previousDay }.count,
            size: isWholeClass(lessonID) ? members.count : min(members.count, input.settings.largestGroup),
            oldest: -(members.map(\.lastSubjectDay).min() ?? .distantFuture).timeIntervalSinceReferenceDate,
            order: [UpNextSubject.allCases.firstIndex(of: members[0].subject) ?? 0]
                + name.unicodeScalars.map { Int($0.value) }
        )
    }
}
