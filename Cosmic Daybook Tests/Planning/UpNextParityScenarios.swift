#if !UPNEXT_PARITY_HARNESS
import Foundation
@testable import CosmicDaybook
#else
import Foundation
#endif

/// Seeded, made-up classes for the parity check of plan "Up next rules in
/// Settings": with every setting at its standard value the planner must give
/// exactly what the fingerprints in `UpNextParityGolden` say. They were first
/// taken from the engine at main 1239cf6ba by compiling this file with the
/// engine's own files (`-D UPNEXT_PARITY_HARNESS`) and printing
/// `UpNextParityScenarios.fingerprints()`; plan "Up next in three layers"
/// changed the standard (momentum and variety built in), so they are taken
/// again through `UpNextParityTests` (see there).
enum UpNextParityScenarios {
    static let count = 300

    /// A small linear congruential generator: the same seed, the same class, on every machine.
    struct Seeded {
        var state: UInt64
        init(_ seed: Int) { state = UInt64(seed) &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407 }
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state >> 33
        }
        mutating func int(_ range: ClosedRange<Int>) -> Int {
            range.lowerBound + Int(next() % UInt64(range.count))
        }
        mutating func chance(_ percent: Int) -> Bool { int(0...99) < percent }
        mutating func pick<T>(_ items: [T]) -> T { items[int(0...(items.count - 1))] }
    }

    static func day(_ number: Int) -> Date {
        Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(number) * 86_400)
    }

    static func input(seed: Int) -> UpNextInput {
        var rng = Seeded(seed)
        let past = (1...rng.int(6...25)).reversed().map { day(-$0) }
        let upcoming = (1...rng.int(1...5)).map { day($0) }
        let children = (0..<rng.int(3...14)).map { index in
            UpNextChild(id: "c\(index)", name: "Child \(Character(UnicodeScalar(65 + index)!))",
                        isAdolescent: rng.chance(15))
        }
        var input = UpNextInput(
            today: day(0), pastSchoolDays: past, upcomingSchoolDays: upcoming, children: children,
            lessons: [:], strandLessons: [:], currentStrands: [:], given: [:]
        )
        let strands = addStrands(&input, &rng)
        for child in children { addChild(child.id, strands: strands, to: &input, &rng) }
        addDays(&input, &rng)
        addPlans(&input, &rng)
        var settings = UpNextSettings.standard
        settings.modes = rng.chance(50) ? [:] : [.language: .inOrder]
        input.settings = settings
        return input
    }

    /// One to three strands per subject, 3 to 9 lessons each.
    private static func addStrands(_ input: inout UpNextInput, _ rng: inout Seeded) -> [UpNextSubject: [UpNextStrand]] {
        var strandsBySubject: [UpNextSubject: [UpNextStrand]] = [:]
        for subject in UpNextSubject.allCases {
            for number in 0..<rng.int(1...3) {
                let strand = UpNextStrand(area: subject.title, sequence: "\(subject.rawValue)\(number)")
                let ids = (0..<rng.int(3...9)).map { "\(strand.sequence)-\($0)" }
                for (place, id) in ids.enumerated() {
                    input.lessons[id] = UpNextLesson(id: id, name: "\(strand.sequence) lesson \(place)", strand: strand)
                }
                input.strandLessons[strand] = ids
                strandsBySubject[subject, default: []].append(strand)
                if rng.chance(8) { input.wholeClassStrands.insert(strand) }
                if ids.count > 3, rng.chance(20) { input.prerequisites[ids[2]] = [ids[1]] }
            }
        }
        return strandsBySubject
    }

    private static func addChild(
        _ child: String, strands: [UpNextSubject: [UpNextStrand]], to input: inout UpNextInput, _ rng: inout Seeded
    ) {
        let past = input.pastSchoolDays
        var current: [UpNextSubject: [UpNextStrand]] = [:]
        for subject in UpNextSubject.allCases where !rng.chance(10) {
            let options = strands[subject] ?? []
            current[subject] = rng.chance(15) && options.count > 1 ? Array(options.prefix(2)) : [rng.pick(options)]
        }
        input.currentStrands[child] = current
        for strand in UpNextSubject.allCases.flatMap({ current[$0] ?? [] }) {
            let ids = input.strandLessons[strand] ?? []
            for id in ids.prefix(rng.int(0...max(0, ids.count - 1))) {
                input.given[child, default: [:]][id] = rng.chance(5) ? [] : [rng.pick(past)]
            }
        }
        let lessons = Array(input.lessons.keys).sorted()
        if rng.chance(20) { input.resting[child] = [rng.pick(UpNextSubject.allCases)] }
        if rng.chance(20) {
            let marks = rng.chance(50) ? [input.today] : [rng.pick(past + [input.today]), rng.pick(past)]
            input.notReady[child] = [rng.pick(lessons): marks]
        }
        if rng.chance(15) {
            let flag = UpNextPresentAgain(since: rng.pick(past), struggling: rng.chance(50))
            input.presentAgain[child] = [rng.pick(lessons): flag]
        }
        if rng.chance(15) { input.stalePractice[child] = [rng.pick(lessons)] }
        let language = (strands[.language] ?? []).flatMap { input.strandLessons[$0] ?? [] }
        if rng.chance(50) { input.ready[child] = Set((0..<rng.int(1...3)).map { _ in rng.pick(language) }) }
        if rng.chance(10) { input.notToday.insert(child) }
    }

    private static func addDays(_ input: inout UpNextInput, _ rng: inout Seeded) {
        let ids = input.children.map(\.id)
        for target in [input.today] + input.upcomingSchoolDays {
            if rng.chance(30) { input.absent[target] = Set((0..<rng.int(1...3)).map { _ in rng.pick(ids) }) }
            if rng.chance(20) { input.away[target] = [rng.chance(50) ? .morning : .afternoon: [rng.pick(ids)]] }
            if rng.chance(50) { input.adolescentTurnDays.insert(target) }
        }
    }

    private static func addPlans(_ input: inout UpNextInput, _ rng: inout Seeded) {
        let ids = input.children.map(\.id)
        let lessons = Array(input.lessons.keys).sorted()
        for number in 0..<rng.int(0...3) {
            input.plans.append(UpNextPlan(
                id: "p\(number)", lessonID: rng.pick(lessons), day: rng.pick([input.today] + input.upcomingSchoolDays),
                children: Array(Set((0..<rng.int(1...3)).map { _ in rng.pick(ids) })).sorted(),
                half: rng.chance(50) ? nil : (rng.chance(50) ? .morning : .afternoon), isTarget: rng.chance(70)
            ))
        }
        if rng.chance(20) {
            input.unrecordedPlans.append(UpNextPlan(
                id: "u0", lessonID: rng.pick(lessons), day: rng.pick(input.pastSchoolDays), children: [rng.pick(ids)]
            ))
        }
        for _ in 0..<rng.int(0...2) where ids.count > 1 {
            let one = rng.pick(ids), other = rng.pick(ids)
            if one != other { input.pairs.append(UpNextPair(rng.chance(50) ? .apart : .together, one, other)) }
        }
        if rng.chance(20) { input.heldSince[rng.pick(ids) + "|" + rng.pick(lessons)] = rng.pick(input.pastSchoolDays) }
    }

    /// Every part of the result, in a fixed order.
    static func describe(_ result: UpNextResult) -> String {
        func day(_ value: UpNextDay) -> String {
            let picks = value.picks.map { pick in
                [pick.lessonID, pick.subject.rawValue, pick.children.joined(separator: ","), pick.half.rawValue,
                 "\(pick.isTarget)\(pick.isGiven)\(pick.isWholeClass)\(pick.isSecond)", pick.planID ?? "-",
                 pick.notes.joined(separator: "/"), pick.readyChecks.joined(separator: "/")].joined(separator: ";")
            }
            return "\(value.day.timeIntervalSinceReferenceDate)|" + picks.joined(separator: "#") + "|"
                + value.firstInLineNext.joined(separator: ",") + "|" + value.held.sorted().joined(separator: ",") + "|"
                + value.postponed.sorted().joined(separator: ",")
        }
        let grid = result.grid.keys.sorted().map { child in
            let cells = UpNextSubject.allCases.map { subject in result.grid[child]?[subject].map { "\($0)" } ?? "-" }
            return child + ":" + cells.joined(separator: ",")
        }
        let none = result.noStrand.keys.sorted().map { "\($0.rawValue):\(result.noStrand[$0] ?? [])" }
        return ([day(result.today)] + result.preview.map(day) + grid + none + result.flags.map(\.id).sorted())
            .joined(separator: "\n")
    }

    /// FNV-1a, 64 bits, over the description's UTF-8.
    static func fingerprint(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return hash
    }

    static func fingerprints() -> [UInt64] {
        (0..<count).map { fingerprint(describe(UpNextEngine.plan(input(seed: $0)))) }
    }
}
