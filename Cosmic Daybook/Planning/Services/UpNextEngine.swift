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
//  2. Every other child offers the next lesson of each current strand (or
//     each lesson marked ready for her). There is no wait between lessons
//     in a subject (Danny, 2026-12-11: "There should not be a rule that
//     makes a student wait 5 days automatically for the next lesson in a
//     strand"). A strand whose next lesson is already planned for a later
//     day offers nothing until then, and a lesson whose prerequisites she
//     hasn't had isn't offered.
//  3. Children, not lessons, are picked (`UpNextPlanner+ChildFirst`): the
//     child who has gone longest without a lesson leads, takes her
//     longest-waiting strand (a group of 3 or 4 winning among strands that
//     have waited about as long), and everyone else due for that lesson
//     joins, split into even groups past `largestGroup`. A whole-class card
//     (a strand switched to Whole class for now) goes before any other
//     lesson: it is one lesson on the day and fills the subject for its
//     children, takes no child's day, and a child who is away has it
//     another day.
//  Adolescents are on the line in Math and Geometry only, and are picked
//  only on a day the guide has his turn in the adolescent room
//  (`adolescentTurnDays`); a lone one is never held for a group.
//  4. Until no child is left without a lesson; then a second round gives
//     each child who has one a second (in another subject; never an
//     adolescent), which `assignHalves` puts in the other half and the
//     timing rule places only if there's time and not in a half where she
//     already has one (Danny, 2026-12-11: "Allow more when there's time and
//     it's the best fit. No student should have two in the morning or two
//     in the afternoon unless I specifically ask"). There is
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
        planner.addReadyChecks(&today)
        let grid = planner.grid(today: today)

        var preview: [UpNextDay] = []
        for offset in input.upcomingSchoolDays.indices {
            var day = planner.planDay(at: todayIndex + 1 + offset, isToday: false)
            planner.assignHalves(&day)
            planner.addReadyChecks(&day)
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
    /// child → strand → the days she had a lesson in it (real and simulated).
    var strandDays: [String: [UpNextStrand: [Date]]] = [:]
    /// child → lessons she has had (real and simulated).
    var had: [String: Set<String>] = [:]
    /// "child|lesson": Present again flags already given again on the line.
    var presentedAgain: Set<String> = []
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
                if let strand = input.lessons[lessonID]?.strand {
                    strandDays[child, default: [:]][strand, default: []].append(contentsOf: givenDays)
                }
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

    /// The subject a given lesson counted as for her: its area's.
    func subjectOfGiven(lessonID: String, child: String) -> UpNextSubject? {
        input.lessons[lessonID]?.subject
    }

    /// A plan covers its lesson's own subject (an old History plan's
    /// `countsAs` is no longer read).
    func subject(of plan: UpNextPlan) -> UpNextSubject? {
        input.lessons[plan.lessonID]?.subject
    }

    func lastDay(_ dates: [Date]?, before day: Date) -> Date {
        (dates ?? []).filter { $0 < day }.max() ?? .distantPast
    }

    // MARK: Modes

    func mode(_ subject: UpNextSubject) -> UpNextMode { input.settings.mode(subject) }

    /// Whether a pick in the subject takes a place in the day: every
    /// subject since "Whole class" became one big group (2026-12-11).
    func countsTowardDay(_ subject: UpNextSubject) -> Bool { mode(subject) != .wholeClass }

    /// The subject a lesson marked ready counts as: its area's.
    func readySubject(_ lessonID: String) -> UpNextSubject? { input.lessons[lessonID]?.subject }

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

    /// Lessons that wait today for everyone: a child was marked Not ready on
    /// one today, on no more than `UpNextSettings.groupWaitsDays` days in all
    /// (on the first two, by default, the whole lesson waits a day with her;
    /// after that the others go ahead).
    var waitingToday: Set<String> {
        var lessons = Set<String>()
        for marks in input.notReady.values {
            for (lessonID, days) in marks
            where days.contains(input.today) && Set(days).count <= input.settings.groupWaitsDays {
                lessons.insert(lessonID)
            }
        }
        return lessons
    }

    /// "Check Naomi is ready for Long Division.": on each pick, for a child
    /// marked Not ready on its lesson before that day, or whose practice on
    /// the lesson before it in its strand is untouched or stale.
    func addReadyChecks(_ day: inout UpNextDay) {
        for index in day.picks.indices where !day.picks[index].isGiven {
            let pick = day.picks[index]
            let lesson = input.lessons[pick.lessonID]?.name ?? "this lesson"
            let before = lessonBefore(pick.lessonID)
            for child in pick.children.sorted() {
                let wasNotReady = notReady(child: child, lessonID: pick.lessonID, today: false, on: day.day)
                let practiceStale = before.map { input.stalePractice[child]?.contains($0) == true } ?? false
                if let flag = input.presentAgain[child]?[pick.lessonID],
                   !(input.given[child]?[pick.lessonID] ?? []).contains(where: { $0 > flag.since }) {
                    let line = "\(names[child] ?? "She") gets it again"
                        + (flag.struggling ? ": she was struggling with it." : ".")
                    if !day.picks[index].notes.contains(line) { day.picks[index].notes.append(line) }
                }
                guard wasNotReady || practiceStale else { continue }
                let line = "Check \(names[child] ?? "she") is ready for \(lesson)."
                guard !day.picks[index].readyChecks.contains(line) else { continue }
                day.picks[index].readyChecks.append(line)
                day.picks[index].notes.append(line)
            }
        }
    }

    /// The lesson just before `lessonID` in its strand.
    func lessonBefore(_ lessonID: String) -> String? {
        guard let strand = input.lessons[lessonID]?.strand, let lessons = input.strandLessons[strand],
              let place = lessons.firstIndex(of: lessonID), place > 0 else { return nil }
        return lessons[place - 1]
    }

    /// The next lesson in her strand she hasn't had, skipping any already on
    /// a later plan for her.
    func nextLesson(child: String, strand: UpNextStrand, asOfDayStart: Bool = false) -> String? {
        let planned = Set(input.plans.filter { $0.children.contains(child) }.map(\.lessonID))
            .union(input.plannedLater[child] ?? [])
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
            if countsTowardDay(subject) { busy.formUnion(plan.children) }
            record(children: plan.children, lessonID: plan.lessonID, subject: subject, on: date)
        }

        // Absent children count as missing from their group; Not today only
        // takes her out of today's line (candidateGroups).
        let missing = input.absent[date] ?? []
        if isToday, input.todayWritten { return day }
        var settled = Set(day.picks.map(\.lessonID))
        // The other class's lessons in the teacher's time with them first
        // (Merged classes add-on); after it, none of them is in an upper round.
        if input.otherClass != nil { planOtherClass(at: index, busy: &busy, settled: settled, day: &day) }
        // Each child's first lesson of the day, then, once no one is left
        // without one, a second for whoever has a first (in the other half
        // of the day; the timing rule places it only if there's time).
        pickRound(at: index, busy: &busy, settled: &settled, day: &day)
        var count: [String: Int] = [:]
        for pick in day.picks where countsTowardDay(pick.subject) {
            for child in pick.children { count[child, default: 0] += 1 }
        }
        // An adolescent has only her lesson in the turn.
        var seconds = Set(input.children.map(\.id).filter { count[$0] != 1 }).union(adolescents)
        pickRound(at: index, busy: &seconds, settled: &settled, day: &day, second: true)

        // Due, free and here, but not reached: first in line next time.
        let left = candidateGroups(at: index, busy: busy, settled: [])
            .filter { !isWholeClass($0.key) }
            .filter { !day.held.contains(UpNextEngine.holdKey(childID: $0.value[0].child, lessonID: $0.key)) }
            .flatMap(\.value).map(\.child).filter { !missing.contains($0) }
        day.firstInLineNext = Array(Set(left)).sorted { (names[$0] ?? $0) < (names[$1] ?? $1) }
        return day
    }

    /// Applies the missing-child rule to a lesson's group (everyone due for
    /// it, the lead child first): when half or more are absent it waits for
    /// them, at most `postpones` school days. Nil when it waits; else
    /// whoever is here, to be split into even groups (`evenGroups`).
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
        if !gone.isEmpty {
            // Keyed by who is away, so a group that changes shape day to day
            // still counts its waits together.
            let key = UpNextEngine.groupKey(lessonID: lessonID, children: gone.map(\.child))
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

        return present
    }

    /// lesson → the children due for it, best first.
    func candidateGroups(at index: Int, busy: Set<String>, settled: Set<String>) -> [String: [Candidate]] {
        let date = days[index]
        var groups: [String: [Candidate]] = [:]
        let isToday = date == input.today
        let skipped = isToday ? input.notToday : []
        let waiting = isToday ? waitingToday : []
        for child in input.children.map(\.id)
        where !busy.contains(child) && !skipped.contains(child) && isOnLine(child: child, on: date) {
            let lastAny = (subjectDays[child] ?? [:]).values.map { lastDay($0, before: date) }.max() ?? .distantPast
            for subject in UpNextSubject.allCases
            where countsTowardDay(subject) && plans(child: child, subject: subject)
                && !isCovered(child: child, subject: subject, at: index)
                && !isWaitingOnAnswer(child: child, subject: subject)
                && !isBarred(child: child, subject: subject, on: date) {
                for lessonID in offered(child: child, subject: subject) {
                    guard !settled.contains(lessonID), !waiting.contains(lessonID),
                          !(isToday && notReady(child: child, lessonID: lessonID, today: true, on: date))
                    else { continue }
                    groups[lessonID, default: []].append(Candidate(
                        child: child, lessonID: lessonID, subject: subject,
                        firstForLesson: notReady(child: child, lessonID: lessonID, today: false, on: date)
                            || isPresentAgain(child: child, lessonID: lessonID),
                        lastAnyDay: lastAny,
                        lastSubjectDay: lastDay(subjectDays[child]?[subject], before: date)
                    ))
                }
            }
        }
        for (lessonID, members) in wholeClassGroups(at: index, settled: settled) where !waiting.contains(lessonID) {
            groups[lessonID] = members
        }
        return groups.mapValues { $0.sorted(by: precedes) }
    }

    /// The lessons she could take in a subject: the next in each strand ("In
    /// order"), or those marked ready for her she hasn't had and that aren't
    /// already planned ("When ready").
    func offered(child: String, subject: UpNextSubject) -> [String] {
        let again = presentAgain(child: child, subject: subject)
        // While a flag stands in a strand, she doesn't move on in it.
        let held = Set(again.compactMap { input.lessons[$0]?.strand })
        return again + ownOffered(child: child, subject: subject).filter { lessonID in
            !again.contains(lessonID) && !(input.lessons[lessonID].map { held.contains($0.strand) } ?? false)
        }
    }

    /// Lessons flagged Present again (or Struggling) for her in the subject,
    /// not given again since: offered first, whether she had them or not.
    func presentAgain(child: String, subject: UpNextSubject) -> [String] {
        let planned = Set(input.plans.filter { $0.children.contains(child) }.map(\.lessonID))
            .union(input.plannedLater[child] ?? [])
        return (input.presentAgain[child] ?? [:]).keys.filter { lessonID in
            input.lessons[lessonID]?.subject == subject && !planned.contains(lessonID)
                && isPresentAgain(child: child, lessonID: lessonID)
        }.sorted()
    }

    /// Whether her Present again flag on the lesson still stands: set, and
    /// the lesson not given to her since (on the record or on the line).
    func isPresentAgain(child: String, lessonID: String) -> Bool {
        guard let flag = input.presentAgain[child]?[lessonID],
              !presentedAgain.contains(UpNextEngine.holdKey(childID: child, lessonID: lessonID)) else { return false }
        // Given again after the day it was flagged (a note on the lesson just given flags that same day).
        return !(input.given[child]?[lessonID] ?? []).contains { $0 > flag.since }
    }

    func ownOffered(child: String, subject: UpNextSubject) -> [String] {
        switch mode(subject) {
        case .wholeClass:
            return []
        case .inOrder:
            return strands(child: child, subject: subject)
                .filter { !input.wholeClassStrands.contains($0) && !waitsOnPlan(child: child, strand: $0) }
                .compactMap { nextLesson(child: child, strand: $0) }
                .filter { hasPrerequisites(child: child, lessonID: $0) }
        case .whenReady:
            let had = had[child] ?? []
            let planned = Set(input.plans.filter { $0.children.contains(child) }.map(\.lessonID))
                .union(input.plannedLater[child] ?? [])
            return (input.ready[child] ?? []).filter { lessonID in
                readySubject(lessonID) == subject && !had.contains(lessonID) && !planned.contains(lessonID)
                    && !isWholeClass(lessonID) && hasPrerequisites(child: child, lessonID: lessonID)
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

}
