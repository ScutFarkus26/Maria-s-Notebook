//
//  UpNextPlanner+ChildFirst.swift
//  Cosmic Daybook
//
//  Up next's order (Danny, 2026-12-11): children first, not lessons.
//  1. Whole-class cards go first, as before.
//  2. The child who has gone longest without any lesson leads (a child with
//     a strand untouched for a school week goes ahead of one without, on a
//     tie). She always gets a lesson.
//  3. Her lesson: from the strands (and ready lessons) that have waited
//     about as long as her longest (`aboutAsLong`), the one that makes a
//     group of 3 or 4 (then 2 or 5, then alone); then the longest wait, then
//     a strand she's already moving in. A lesson she'd be alone for, with a
//     classmate one or two lessons behind, waits up to `waitForGroupDays`
//     school days for them while she has another strand's lesson, unless the
//     strand has gone a week untouched. "Not ready" on a lesson puts it first
//     for her the next day.
//  4. Everyone else due for the same lesson joins, longest-waiting first,
//     except a child out the next school day (she has it when she's back).
//     When half the group or more is absent, it waits for them
//     (`decide`). Too many for one group: split into even ones (`evenGroups`).
//

import Foundation

nonisolated extension UpNextPlanner {

    /// Lessons whose wait is within this of her longest count as waiting
    /// about as long (so a group can win).
    static let aboutAsLong: TimeInterval = 3 * 86_400
    /// A strand untouched this long misses its weekly check (How it plans,
    /// step 2: five school days, read as a calendar week as it always was).
    var week: TimeInterval { input.settings.untouchedInterval }
    /// A Biology, Geography or History lesson this many children are due for
    /// is planned first, as one big group.
    static let bigGroupLeast = 3

    /// Picks lessons for the children not in `busy` until none is left,
    /// adding each pick's children to `busy`.
    mutating func pickRound(
        at index: Int, busy: inout Set<String>, settled: inout Set<String>, day: inout UpNextDay, second: Bool = false
    ) {
        let date = days[index]
        let missing = input.absent[date] ?? []
        let outTomorrow = index + 1 < days.count ? input.absent[days[index + 1]] ?? [] : []
        while let (lessonID, members) = wholeClassGroups(at: index, settled: settled)
            .filter({ $0.value.contains { !busy.contains($0.child) } })
            .min(by: { $0.key < $1.key }) {
            settled.insert(lessonID)
            // One big group: it is each child's lesson, so a child who already has one sits it out.
            let free = members.filter { !busy.contains($0.child) }
            guard let chosen = decide(lessonID: lessonID, members: free, missing: missing, at: index, day: &day)
            else { continue }
            add(chosen, lessonID: lessonID, second: second, busy: &busy, day: &day, why: Self.wholeClassWhy)
        }
        // Biology, Geography and History are one big group (2026-12-11): a
        // lesson three or more children are due for, when its turn has come in
        // the rotation for most of them, goes next for all of them at once, so
        // the class isn't split over days by who was free first.
        while let (lessonID, members) = bigGroupsDue(at: index, busy: busy, settled: settled)
            .filter({ $0.1.count >= Self.bigGroupLeast })
            .max(by: { $0.1.count == $1.1.count ? $0.0 > $1.0 : $0.1.count < $1.1.count }) {
            settled.insert(lessonID)
            guard let chosen = decide(lessonID: lessonID, members: members, missing: missing, at: index, day: &day)
            else { continue }
            add(chosen, lessonID: lessonID, second: second, busy: &busy, day: &day, why: Self.bigGroupWhy)
        }
        while true {
            let groups = candidateGroups(at: index, busy: busy, settled: settled).filter { !isWholeClass($0.key) }
            var options: [String: [Candidate]] = [:]
            for members in groups.values {
                for member in members where !missing.contains(member.child) {
                    options[member.child, default: []].append(member)
                }
            }
            // A lesson held for a classmate earlier today stays held in the second round.
            for (child, list) in options {
                let kept = list.filter { !day.held.contains(UpNextEngine.holdKey(childID: child, lessonID: $0.lessonID)) }
                options[child] = kept.isEmpty ? nil : kept
            }
            guard let lead = options.keys.min(by: { leads($0, before: $1, options: options, on: date) }) else { break }
            // How many would be in her group: her and everyone else due for it who is here today and tomorrow.
            let out = missing.union(outTomorrow)
            let size = { (option: Candidate) in
                1 + (groups[option.lessonID] ?? []).filter { $0.child != lead && !out.contains($0.child) }.count
            }
            guard let choice = choose(for: lead, from: options[lead] ?? [], size: size, on: date, day: &day)
            else { break }
            settled.insert(choice.lessonID)
            // Absent today stays in, so the lesson can wait for her (`decide`).
            let joiners = (groups[choice.lessonID] ?? []).filter { member in
                member.child != lead && (missing.contains(member.child) || !outTomorrow.contains(member.child))
            }
            guard let chosen = decide(
                lessonID: choice.lessonID, members: keepingApart([choice] + joiners, missing: missing), missing: missing,
                at: index, day: &day
            ) else { continue }
            let special = specialCaseNote(lead: lead, choice: choice, options: options, size: size, on: date)
            for group in evenGroups(chosen) {
                let isLeads = group.contains { $0.child == lead }
                let line = isLeads
                    ? why(lead: lead, choice: choice, options: options[lead] ?? [], group: group, on: date,
                          adding: special?.words)
                    : nil
                add(group, lessonID: choice.lessonID, second: second, busy: &busy, day: &day, why: line,
                    specialCaseID: isLeads ? special?.id : nil)
            }
        }
    }

    mutating func add(
        _ group: [Candidate], lessonID: String, second: Bool, busy: inout Set<String>, day: inout UpNextDay,
        why: String? = nil, specialCaseID: String? = nil
    ) {
        var pick = UpNextPick(
            lessonID: lessonID, subject: group[0].subject, children: group.map(\.child),
            isWholeClass: isWholeClass(lessonID)
        )
        pick.isSecond = second
        pick.why = why
        pick.specialCaseID = specialCaseID
        pick.notes = suggestions(for: pick, lesson: input.lessons[lessonID], busy: busy)
        day.picks.append(pick)
        // Every lesson is the child's lesson, a whole-class card included (2026-12-11).
        busy.formUnion(pick.children)
        for child in pick.children where isPresentAgain(child: child, lessonID: lessonID) {
            presentedAgain.insert(UpNextEngine.holdKey(childID: child, lessonID: lessonID))
        }
        record(children: pick.children, lessonID: lessonID, subject: pick.subject, on: day.day)
    }

    /// Who leads: a child past the safety limit first, then a move up or
    /// move down (`UpNextPlanner+SpecialCases`; not with `moves` false), then
    /// How it plans' order (`UpNextPlanner+Lead`; by default the longest
    /// without any lesson, then one with a strand that has gone a week
    /// untouched), then by name.
    func leads(
        _ lhs: String, before rhs: String, options: [String: [Candidate]], on date: Date, moves: Bool = true
    ) -> Bool {
        let left = options[lhs]?.first?.lastAnyDay ?? .distantPast
        let right = options[rhs]?.first?.lastAnyDay ?? .distantPast
        let limit = (pastChildLimit(left, on: date), pastChildLimit(right, on: date))
        if limit.0 != limit.1 { return limit.0 }
        if moves {
            let rank = (moveRank(lhs, options: options, on: date), moveRank(rhs, options: options, on: date))
            if rank.0 != rank.1 { return rank.0 > rank.1 }
        }
        for rule in input.settings.activeLeadOrder {
            if rule == .longest {
                if left != right { return left < right }
                continue
            }
            let (one, other) = (leadRule(rule, lhs, options: options, on: date),
                                leadRule(rule, rhs, options: options, on: date))
            if one != other { return one }
        }
        return (names[lhs] ?? lhs) < (names[rhs] ?? rhs)
    }

    /// Her lesson, by the rules in the header; records the lessons held for
    /// a classmate. Nil only when she has none.
    private mutating func choose(
        for lead: String, from options: [Candidate], size: (Candidate) -> Int, on date: Date, day: inout UpNextDay
    ) -> Candidate? {
        let chosen = bestOption(for: lead, from: options, size: size, on: date)
        if chosen.anyFree {
            for option in chosen.held {
                let key = UpNextEngine.holdKey(childID: lead, lessonID: option.lessonID)
                heldSince[key] = heldSince[key] ?? date
                if !day.held.contains(key) { day.held.append(key) }
            }
        }
        return chosen.best
    }

    /// `bestOption`'s answer: her lesson, and the lessons held for a
    /// classmate (recorded only when something else was left to her).
    struct Choice {
        let best: Candidate?
        let held: [Candidate]
        let anyFree: Bool
    }

    /// Her lesson, the lessons held for a classmate, and the rest. With
    /// `moves` (`UpNextPlanner+SpecialCases`), a move up's subject is never
    /// held and goes first, and a move down's goes last; without, the lesson
    /// she'd have had but for them (the Why line compares the two).
    func bestOption(
        for lead: String, from options: [Candidate], size: (Candidate) -> Int, on date: Date, moves: Bool = true
    ) -> Choice {
        let held = options.filter { option in
            let key = UpNextEngine.holdKey(childID: lead, lessonID: option.lessonID)
            guard size(option) == 1, mode(option.subject) == .inOrder, !adolescents.contains(lead),
                  wait(option, on: date) < week, !isPastStrandLimit(option, on: date),
                  !(moves && isMovedUp(lead, subject: option.subject, on: date)),
                  someoneBehind(lessonID: option.lessonID, besides: [lead]) else { return false }
            return schoolDays(from: heldSince[key] ?? date, to: date) < input.settings.waitForGroupDays
        }
        let heldIDs = Set(held.map(\.lessonID))
        let free = options.filter { !heldIDs.contains($0.lessonID) }
        var pool = free.isEmpty ? options : free
        // Safety limit (step 2): a strand waiting past it goes before any
        // other, a move up's or move down's subject included.
        let pastLimit = pool.filter { isPastStrandLimit($0, on: date) }
        if !pastLimit.isEmpty { pool = pastLimit }
        if moves { pool = preferringMoves(pool, for: lead, on: date) }
        let longest = pool.map { wait($0, on: date) }.max() ?? 0
        let best = pool.filter { wait($0, on: date) >= longest - Self.aboutAsLong }.max { lhs, rhs in
            let left = (lhs.firstForLesson ? 1 : 0, isOverdue(lhs, date) ? 1 : 0, groupScore(size(lhs)))
            let right = (rhs.firstForLesson ? 1 : 0, isOverdue(rhs, date) ? 1 : 0, groupScore(size(rhs)))
            if left != right { return left < right }
            if wait(lhs, on: date) != wait(rhs, on: date) { return wait(lhs, on: date) < wait(rhs, on: date) }
            if isMoving(lead, lhs) != isMoving(lead, rhs) { return !isMoving(lead, lhs) }
            return order(rhs).lexicographicallyPrecedes(order(lhs))
        }
        return Choice(best: best, held: held, anyFree: !free.isEmpty)
    }

    /// From `bestGroupFrom` (3) up is best, then a smaller group, then
    /// alone; more than one group's worth splits into even groups. Three,
    /// four or five ready together score alike (Danny, 2026-12-11: keep a
    /// ready five whole).
    func groupScore(_ size: Int) -> Int {
        if size <= 1 { return 0 }
        return size >= input.settings.bestGroupFrom ? 3 : 2
    }

    /// The group split evenly when it's more than the largest group (never
    /// in Biology, Geography or History, given as one big group):
    /// 6 is 3 and 3, 7 is 4 and 3, 10 is 5 and 5. In order, so the
    /// longest-waiting are together in the first.
    func evenGroups(_ members: [Candidate]) -> [[Candidate]] {
        let largest = max(1, input.settings.largestGroup)
        guard members.count > largest, !isWholeClass(members[0].lessonID), !members[0].subject.isBigGroup
        else { return [members] }
        let count = (members.count + largest - 1) / largest
        var groups: [[Candidate]] = []
        var start = 0
        for index in 0..<count {
            let size = members.count / count + (index < members.count % count ? 1 : 0)
            groups.append(Array(members[start..<(start + size)]))
            start += size
        }
        return honoringPairs(groups)
    }

    /// Biology, Geography and History lessons whose turn has come: for at
    /// least half their children, the subject has waited about as long as
    /// anything else she could have today (`aboutAsLong`).
    func bigGroupsDue(at index: Int, busy: Set<String>, settled: Set<String>) -> [(String, [Candidate])] {
        let date = days[index]
        let groups = candidateGroups(at: index, busy: busy, settled: settled)
        var longest: [String: TimeInterval] = [:]
        for members in groups.values {
            for member in members { longest[member.child] = max(longest[member.child] ?? 0, wait(member, on: date)) }
        }
        return groups.compactMap { lessonID, members in
            guard members.first?.subject.isBigGroup == true, !isWholeClass(lessonID) else { return nil }
            let free = members.filter { !busy.contains($0.child) }
            let due = free.filter { wait($0, on: date) >= (longest[$0.child] ?? 0) - Self.aboutAsLong }
            // "Half" by default (How it plans, step 4).
            return due.count * 100 >= free.count * input.settings.bigGroupShare ? (lessonID, free) : nil
        }
    }

    // MARK: Keep together, keep apart

    /// How many of Danny's pairs `groups` break: two kept apart in one
    /// group, or two kept together in different ones.
    func pairsBroken(_ groups: [[Candidate]]) -> Int {
        guard !input.pairs.isEmpty else { return 0 }
        var groupOf: [String: Int] = [:]
        for (index, group) in groups.enumerated() {
            for member in group { groupOf[member.child] = index }
        }
        return input.pairs.filter { pair in
            guard let one = groupOf[pair.first], let other = groupOf[pair.second] else { return false }
            return pair.kind == .apart ? one == other : one != other
        }.count
    }

    /// Even groups with children swapped between them, one swap at a time,
    /// while a swap breaks fewer of Danny's pairs. Sizes never change.
    func honoringPairs(_ groups: [[Candidate]]) -> [[Candidate]] {
        var groups = groups
        var broken = pairsBroken(groups)
        var improved = broken > 0
        while improved {
            improved = false
            search: for left in groups.indices {
                for right in groups.indices where right > left {
                    for one in groups[left].indices {
                        for other in groups[right].indices {
                            var trial = groups
                            (trial[left][one], trial[right][other]) = (groups[right][other], groups[left][one])
                            let count = pairsBroken(trial)
                            if count < broken {
                                groups = trial
                                broken = count
                                improved = broken > 0
                                break search
                            }
                        }
                    }
                }
            }
        }
        return groups
    }

    /// One group (not split, not a big group): a child kept apart from
    /// someone already in it waits for this lesson another day. In order, so
    /// the lead and the longest-waiting stay. A child absent today clashes
    /// with nobody (`decide` settles her), so she can't cost another the lesson.
    func keepingApart(_ members: [Candidate], missing: Set<String> = []) -> [Candidate] {
        let apart = input.pairs.filter { $0.kind == .apart }
        guard !apart.isEmpty, let first = members.first, !first.subject.isBigGroup, !isWholeClass(first.lessonID),
              members.count <= max(1, input.settings.largestGroup) else { return members }
        var kept: [Candidate] = []
        for member in members {
            let clash = !missing.contains(member.child) && kept.contains { other in
                !missing.contains(other.child) && apart.contains { $0.key == UpNextPair(.apart, member.child, other.child).key }
            }
            if !clash { kept.append(member) }
        }
        return kept
    }

    /// How long the lesson's strand has waited for her: since her last
    /// lesson in it, or (a strand not started, a ready lesson) in its subject.
    func wait(_ option: Candidate, on date: Date) -> TimeInterval {
        let strand = input.lessons[option.lessonID]?.strand
        let inStrand = mode(option.subject) == .inOrder
            ? strand.map { lastDay(strandDays[option.child]?[$0], before: date) } ?? .distantPast
            : .distantPast
        let since = inStrand > .distantPast ? inStrand : option.lastSubjectDay
        return min(date.timeIntervalSince(since), 365 * 86_400)
    }

    /// Whether the lesson's strand has gone a school week untouched for her.
    /// An hour's slack: a week holding the spring clock change is an hour
    /// short of seven days (bug hunt 2026-12-15).
    private func isOverdue(_ option: Candidate, _ date: Date) -> Bool { wait(option, on: date) + 3600 >= week }

    /// Whether the option's strand has waited past the limit (built in).
    func isPastStrandLimit(_ option: Candidate, on date: Date) -> Bool {
        wait(option, on: date) - 3600 > Double(input.settings.strandLimitWeeks) * 7 * 86_400
    }

    /// Whether she has had a lesson in the lesson's strand already.
    private func isMoving(_ child: String, _ option: Candidate) -> Bool {
        guard let strand = input.lessons[option.lessonID]?.strand else { return false }
        return !(strandDays[child]?[strand] ?? []).isEmpty
    }

    /// Subjects in the album's order (Math first), then by name, for a full tie.
    private func order(_ option: Candidate) -> [Int] {
        [UpNextSubject.allCases.firstIndex(of: option.subject) ?? 0]
            + (input.lessons[option.lessonID]?.name ?? option.lessonID).unicodeScalars.map { Int($0.value) }
    }
}
