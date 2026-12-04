import Foundation
@testable import CosmicDaybook

/// Builds an `UpNextInput` on numbered days: day 0 is today, negative days
/// are earlier school days, positive ones the preview. Children's ids are
/// their names; a lesson's id is "<strand>-<n>".
struct UpNextFixture {
    var input: UpNextInput

    var settings: UpNextSettings {
        get { input.settings }
        set { input.settings = newValue }
    }

    static func day(_ number: Int) -> Date {
        Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(number) * 86_400)
    }

    init(children: [String], pastDays: Int = 30, upcomingDays: Int = 4) {
        input = UpNextInput(
            today: Self.day(0),
            pastSchoolDays: (1...pastDays).reversed().map { Self.day(-$0) },
            upcomingSchoolDays: (0..<upcomingDays).map { Self.day($0 + 1) },
            children: children.map { UpNextChild(id: $0, name: $0) },
            lessons: [:], strandLessons: [:], currentStrands: [:], given: [:]
        )
        // The rules tests were written for every subject in order; the
        // modes tests set their own.
        input.settings.modes = Dictionary(uniqueKeysWithValues: UpNextSubject.allCases.map { ($0, .inOrder) })
    }

    /// Marks lessons ready for her (an Inbox plan naming her).
    mutating func ready(_ child: String, _ lessonIDs: String...) {
        input.ready[child, default: []].formUnion(lessonIDs)
    }

    /// A strand of `count` lessons; `wholeClass` switches it to Whole class for now.
    mutating func strand(_ area: String, _ sequence: String, count: Int, wholeClass: Bool = false) {
        let strand = UpNextStrand(area: area, sequence: sequence)
        let ids = (1...count).map { "\(sequence)-\($0)" }
        input.strandLessons[strand] = ids
        for id in ids {
            input.lessons[id] = UpNextLesson(id: id, name: id, strand: strand)
        }
        if wholeClass { input.wholeClassStrands.insert(strand) }
    }

    mutating func current(_ child: String, _ subject: UpNextSubject, _ sequence: String) {
        guard let strand = input.strandLessons.keys.first(where: { $0.sequence == sequence }) else { return }
        input.currentStrands[child, default: [:]][subject, default: []].append(strand)
    }

    /// Gives her the lesson on a day counted from today (0, -1, …).
    mutating func give(_ child: String, _ lessonID: String, on number: Int) {
        input.given[child, default: [:]][lessonID, default: []].append(Self.day(number))
    }
}
