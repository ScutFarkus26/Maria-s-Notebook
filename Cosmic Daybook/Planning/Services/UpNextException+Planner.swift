//
//  UpNextException+Planner.swift
//  Cosmic Daybook
//
//  Exceptions entering the planner (`apply`): not available → absent or
//  away, pause → resting, apart or together → pairs, two in a half day →
//  `mayDoubleUp`. The special cases of plan "Up next in three layers"
//  (move up, move down, only in, not on, at most a number a week) go in day
//  by day as `UpNextInput.specialCases`, only the ones in force (the newer
//  of two that clash); not on with no subject is "isn't available".
//

import Foundation

nonisolated extension UpNextException {

    /// The kinds the planner reads day by day (plan "Up next in three
    /// layers", step 4): they bind only Up next's own picks.
    static let plannerKinds: Set<Kind> = [.moveUp, .moveDown, .onlyIn, .notOn, .atMostPerWeek]

    /// Puts the exceptions that hold on the line's days into its input. Of
    /// two that clash, only the newer counts on a day both hold (`inForce`).
    static func apply(_ exceptions: [UpNextException], to input: inout UpNextInput, calendar: Calendar) {
        let known = Dictionary(input.children.map { ($0.id.uppercased(), $0.id) }, uniquingKeysWith: { one, _ in one })
        let pairsToday = Set(inForce(exceptions.filter(\.kind.isPair), on: input.today, calendar: calendar).map(\.id))
        for exception in exceptions where !plannerKinds.contains(exception.kind) {
            let children = exception.children.compactMap { known[$0.uppercased()] }
            guard children.count == exception.children.count, !children.isEmpty else { continue }
            applyKind(exception, children: children, pairsToday: pairsToday, to: &input, calendar: calendar)
        }
        applySpecialCases(exceptions.filter { plannerKinds.contains($0.kind) }, to: &input, calendar: calendar)
    }

    /// One exception of the first five kinds, for `children` (all on the line).
    private static func applyKind(
        _ exception: UpNextException, children: [String], pairsToday: Set<String>, to input: inout UpNextInput,
        calendar: Calendar
    ) {
        switch exception.kind {
        case .unavailable:
            for day in [input.today] + input.upcomingSchoolDays where exception.holds(on: day, calendar: calendar) {
                markAway(children, half: exception.part.half, on: day, in: &input)
            }
        case .pauseSubject:
            guard let subject = exception.subject, exception.holds(on: input.today, calendar: calendar) else { return }
            input.resting[children[0], default: []].insert(subject)
        case .keepApart, .keepWith:
            guard children.count == 2, pairsToday.contains(exception.id) else { return }
            let pair = UpNextPair(exception.kind == .keepApart ? .apart : .together, children[0], children[1])
            input.pairs.removeAll { $0.key == pair.key }
            input.pairs.append(pair)
        case .twoInHalf:
            for day in [input.today] + input.upcomingSchoolDays where exception.holds(on: day, calendar: calendar) {
                input.mayDoubleUp[day, default: []].formUnion(children.map { $0.uppercased() })
            }
        case .moveUp, .moveDown, .onlyIn, .notOn, .atMostPerWeek:
            return
        }
    }

    /// Absent all day, or away for one half of it.
    private static func markAway(_ children: [String], half: UpNextHalf?, on day: Date, in input: inout UpNextInput) {
        if let half {
            input.away[day, default: [:]][half, default: []].formUnion(children)
        } else {
            input.absent[day, default: []].formUnion(children)
        }
    }

    /// The special cases in force on each of the line's days, for each of
    /// their children still on the line that no newer case overrules them
    /// for (`inForce` settles a clash child by child).
    private static func applySpecialCases(
        _ special: [UpNextException], to input: inout UpNextInput, calendar: Calendar
    ) {
        guard !special.isEmpty else { return }
        var known: [String: UpNextChild] = [:]
        for child in input.children where known[child.id.uppercased()] == nil { known[child.id.uppercased()] = child }
        let name = { (child: String) in known[child.uppercased()]?.name ?? "A child" }
        for day in [input.today] + input.upcomingSchoolDays {
            for exception in inForce(special, on: day, calendar: calendar) {
                // Only in for several children counts for those still on the line.
                let children = exception.children.compactMap { known[$0.uppercased()]?.id }
                guard let first = exception.children.first, !children.isEmpty else { continue }
                if exception.kind == .notOn, exception.subject == nil {
                    // With no subject it is "isn't available" on its days.
                    markAway(children, half: exception.part.half, on: day, in: &input)
                    continue
                }
                let words = name(first) + " " + exception.what(names: name)
                for child in children {
                    addSpecialCase(
                        exception, to: &input.specialCases[day, default: [:]][child, default: UpNextSpecialCases()],
                        on: day, words: words, calendar: calendar
                    )
                }
            }
        }
    }

    /// What one special case in force on `day` asks of one of its children.
    /// `words` is its sentence, for the Why line of a lesson an only in placed.
    private static func addSpecialCase(
        _ exception: UpNextException, to cases: inout UpNextSpecialCases, on day: Date, words: String,
        calendar: Calendar
    ) {
        let move = UpNextMove(id: exception.id, up: exception.kind == .moveUp, subject: exception.subject)
        guard let subject = exception.subject else {
            if exception.kind == .moveUp || exception.kind == .moveDown { cases.moves.append(move) }
            return
        }
        switch exception.kind {
        case .moveUp, .moveDown:
            cases.moves.append(move)
        case .onlyIn:
            if exception.allowsDay(calendar.component(.weekday, from: day)) {
                cases.onlyIn[subject] = UpNextOnlyIn(id: exception.id, words: words)
            } else {
                cases.subjectsOff[subject] = exception.id
            }
        case .notOn:
            // `inForce` keeps it to its own days; one for a half reaches the
            // timing rule instead (`UpNextTimingDays.limits`).
            if exception.part.half == nil { cases.subjectsOff[subject] = exception.id }
        case .atMostPerWeek:
            guard let most = exception.perWeek, most > 0,
                  let week = calendar.dateInterval(of: .weekOfYear, for: day) else { return }
            cases.weekLimits.append(UpNextWeekLimit(id: exception.id, subject: subject, most: most, week: week))
        case .unavailable, .keepApart, .keepWith, .twoInHalf, .pauseSubject:
            return
        }
    }
}
