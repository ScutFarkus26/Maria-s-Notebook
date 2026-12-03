import Foundation
import Testing
@testable import CosmicDaybook

/// The day check on the Up next strip: over the daily limit, a child in two
/// lessons in the same half, and a lesson while she is with a co-teacher or
/// gone home. It names the child and what clashes, and says nothing else.
@Suite("Up next day check")
@MainActor
struct UpNextDayCheckTests {

    static let maya = "AAAAAAAA-0000-0000-0000-000000000001"
    static let ora = "AAAAAAAA-0000-0000-0000-000000000002"
    static let noah = "AAAAAAAA-0000-0000-0000-000000000003"
    static let names = [maya: "Maya S", ora: "Ora K", noah: "Noah K"]

    func name(_ id: String) -> String { Self.names[id] ?? "A child" }

    func lesson(
        _ name: String, _ children: [String], start: Int? = nil, half: ScheduleDayHalf? = nil, given: Bool = false
    ) -> UpNextDayCheck.Lesson {
        UpNextDayCheck.Lesson(
            name: name, children: children, start: start,
            half: half ?? start.map { ScheduleDayHalf(minute: $0) }, isGiven: given
        )
    }

    func kodesh(_ children: [String], from start: Int, to end: Int) -> AwayBlock {
        AwayBlock(
            blockID: UUID(), personName: "Morah Devora", title: "Kodesh",
            startMinute: start, endMinute: end, studentIDs: children
        )
    }

    @Test("Nothing off: no lines")
    func quietDay() {
        let lines = UpNextDayCheck.lines(
            lessons: [lesson("Style", [Self.maya], start: 600), lesson("Addition", [Self.ora], half: .afternoon)],
            limit: 6, away: .empty, name: name
        )
        #expect(lines.isEmpty)
    }

    @Test("Over the limit: one line with the count and the limit, given lessons counted")
    func overLimit() {
        let lessons = (1...7).map { lesson("Lesson \($0)", [], given: $0 == 1) }
        let lines = UpNextDayCheck.lines(lessons: lessons, limit: 6, away: .empty, name: name)
        #expect(lines == ["7 lessons today, your limit is 6."])
    }

    @Test("A child in two lessons in the same half is named with both lessons")
    func doubleBooked() {
        let lines = UpNextDayCheck.lines(
            lessons: [
                lesson("Fractions 2", [Self.maya, Self.ora], start: 9 * 60 + 15),
                lesson("Style", [Self.maya], half: .morning),
                lesson("Addition", [Self.maya], half: .afternoon)
            ],
            limit: 6, away: .empty, name: name
        )
        #expect(lines == ["Maya S has two lessons in the morning: Fractions 2 and Style."])
    }

    @Test("Given lessons and lessons with no time or half take no part in the conflicts")
    func givenAndUntimedSkipped() {
        let lines = UpNextDayCheck.lines(
            lessons: [
                lesson("Fractions 2", [Self.maya], start: 9 * 60, given: true),
                lesson("Style", [Self.maya], half: .morning),
                lesson("Planned, no time", [Self.maya])
            ],
            limit: 6, away: .empty, name: name
        )
        #expect(lines.isEmpty)
    }

    @Test("A timed lesson during a co-teacher's group names the child, the teacher and the group")
    func coTeacherClash() {
        let away = AwayDay(blocks: [kodesh([Self.ora], from: 9 * 60, to: 10 * 60)])
        let lines = UpNextDayCheck.lines(
            lessons: [
                lesson("The Nomenclature of Lines", [Self.maya, Self.ora], start: 9 * 60 + 15),
                lesson("Style", [Self.ora], start: 14 * 60)
            ],
            limit: 6, away: away, name: name
        )
        #expect(lines == ["Ora K is with Morah Devora (Kodesh) during The Nomenclature of Lines."])
    }

    @Test("A half-only lesson clashes with a group in that half")
    func halfOnlyClash() {
        let away = AwayDay(blocks: [kodesh([Self.ora, Self.maya], from: 13 * 60, to: 14 * 60)])
        let lines = UpNextDayCheck.lines(
            lessons: [lesson("Addition", [Self.maya, Self.ora], half: .afternoon)],
            limit: 6, away: away, name: name
        )
        #expect(lines == ["Maya S and Ora K are with Morah Devora (Kodesh) during Addition."])
    }

    @Test("Leaving early is named; an absent child is left out of every line")
    func leavingEarlyAndAbsent() {
        let day = Date(timeIntervalSinceReferenceDate: 0)
        let away = AwayDay(blocks: [
            AwayBlock(ScheduleChildAway(studentID: Self.maya, fromMinute: 13 * 60), day: day),
            AwayBlock(ScheduleChildAway(studentID: Self.noah, fromMinute: nil), day: day)
        ])
        let lines = UpNextDayCheck.lines(
            lessons: [
                lesson("Addition", [Self.maya, Self.noah], start: 14 * 60),
                lesson("Style", [Self.noah], half: .afternoon)
            ],
            limit: 6, away: away, name: name
        )
        #expect(lines == ["Maya S leaves early, before Addition."])
    }
}
