import Foundation
import Testing
@testable import CosmicDaybook

/// A child with two or more of the guide's lessons in one half of the day
/// (Danny, 2026-12-13): Schedules warns, naming the child, the lessons and
/// their times, and an Up next exception that lets her have two that half
/// quiets it. It never refuses.
@Suite("Schedules: two lessons in one half of the day")
@MainActor
struct ScheduleTwoInHalfTests {

    private typealias Support = TimetableTestSupport

    private let lanes = [Support.ourClass, Support.adolescentRoom, Support.guide]
    private let simma = UUID().uuidString
    private let noa = UUID().uuidString

    private func minutes(_ hour: Int, _ minute: Int = 0) -> Int { hour * 60 + minute }

    private func lesson(
        _ title: String?, at minute: Int?, half: ScheduleDayHalf = .morning, order: Int = 0, children: [String]
    ) -> ScheduleLessonSnapshot {
        ScheduleLessonSnapshot(id: UUID(), title: title, half: half, minute: minute, order: order, studentIDs: children)
    }

    private func resolve(
        _ lessons: [ScheduleLessonSnapshot],
        changes: [TimetableChangeSnapshot] = [],
        mayDoubleUp: [ScheduleDayHalf: Set<String>] = [:],
        wholeClass: Set<String> = []
    ) -> ScheduleDay {
        ScheduleDayResolver.resolve(ScheduleDayResolver.Input(
            day: Support.monday, lanes: lanes, blocks: [], changes: changes, lessons: lessons,
            mayDoubleUp: mayDoubleUp, wholeClass: wholeClass, calendar: Support.calendar
        ))
    }

    private func twoInHalf(_ day: ScheduleDay) -> [ScheduleDay.Warning] {
        day.warnings.filter { if case .childTwoInHalf = $0 { true } else { false } }
    }

    @Test("9:45 and 10:45 the same morning warn, naming the child, both lessons and their times")
    func twoTimedLessonsInTheMorning() throws {
        let multiple = lesson("The Concept of a Multiple", at: minutes(9, 45), order: 0, children: [simma])
        let subtraction = lesson("Subtraction", at: minutes(10, 45), order: 1, children: [simma])
        let day = resolve([subtraction, multiple])

        let warnings = twoInHalf(day)
        #expect(warnings == [.childTwoInHalf(studentID: simma.uppercased(), half: .morning, lessons: [
            .init(id: multiple.id, title: "The Concept of a Multiple", minute: minutes(9, 45)),
            .init(id: subtraction.id, title: "Subtraction", minute: minutes(10, 45))
        ])])
        let warning = try #require(warnings.first)
        #expect(warning.text(name: { $0 == self.simma.uppercased() ? "Simma Z" : nil })
            == "Simma Z has two lessons this morning: The Concept of a Multiple at 9:45 and Subtraction at 10:45.")
        #expect(warning.lessonID == multiple.id, "a tap scrolls to the first")
        #expect(!day.warnings.contains { if case .lessonsOverlap = $0 { true } else { false } },
                "an hour apart, the lessons themselves don't overlap")
    }

    @Test("A lesson with a set time and one without, in the same half, warn")
    func timedAndUntimed() throws {
        let timed = lesson("Fractions", at: minutes(13, 30), half: .afternoon, order: 0, children: [simma, noa])
        let untimed = lesson("Verbs", at: nil, half: .afternoon, order: 1, children: [simma])
        let warnings = twoInHalf(resolve([timed, untimed]))
        #expect(warnings.count == 1, "only Simma has two")
        #expect(warnings.first?.text(name: { _ in "Simma Z" })
            == "Simma Z has two lessons this afternoon: Fractions at 1:30 and Verbs.")
    }

    @Test("One in the morning and one in the afternoon is fine")
    func oneEachHalf() {
        let morning = lesson("Fractions", at: minutes(11, 30), children: [simma])
        let afternoon = lesson("Verbs", at: minutes(12, 15), half: .afternoon, children: [simma])
        let untimed = lesson("Maps", at: nil, half: .afternoon, children: [noa])
        #expect(twoInHalf(resolve([morning, afternoon, untimed])).isEmpty)
    }

    @Test("Three in one half make one warning naming all three; an untitled lesson reads 'a lesson'")
    func threeInAHalf() {
        let lessons = [
            lesson("Fractions", at: minutes(9), order: 0, children: [simma]),
            lesson(nil, at: minutes(10), order: 1, children: [simma]),
            lesson("Maps", at: nil, order: 2, children: [simma])
        ]
        let warnings = twoInHalf(resolve(lessons))
        #expect(warnings.count == 1)
        #expect(warnings.first?.text(name: { _ in nil })
            == "A child has three lessons this morning: Fractions at 9:00, a lesson at 10:00 and Maps.")
    }

    @Test("A child an Up next exception lets have two that half isn't warned about; the other half still is")
    func exceptionQuietsIt() {
        let lessons = [
            lesson("Fractions", at: minutes(9), children: [simma]),
            lesson("Verbs", at: minutes(10), children: [simma]),
            lesson("Maps", at: minutes(13), half: .afternoon, children: [simma]),
            lesson("Clocks", at: minutes(14), half: .afternoon, children: [simma])
        ]
        let warnings = twoInHalf(resolve(lessons, mayDoubleUp: [.morning: [simma.uppercased()]]))
        #expect(warnings.count == 1)
        guard case let .childTwoInHalf(_, half, _)? = warnings.first else {
            Issue.record("The afternoon should still warn")
            return
        }
        #expect(half == .afternoon)
    }

    @Test("The exception reader turns an Up next exception into who may have two in each half")
    func exceptionReader() {
        let weekday = Support.calendar.component(.weekday, from: Support.monday)
        let exception = UpNextException(kind: .twoInHalf, children: [simma], weekday: weekday, part: .afternoon)
        let allowed = ScheduleDoubleUps.allowed([exception], on: Support.monday, calendar: Support.calendar)
        #expect(allowed == [.afternoon: [simma.uppercased()]])
        let tuesday = Support.calendar.date(byAdding: .day, value: 1, to: Support.monday) ?? Support.monday
        #expect(ScheduleDoubleUps.allowed([exception], on: tuesday, calendar: Support.calendar).isEmpty)
    }

    @Test("On a day the guide is out, his set-aside lessons don't warn")
    func guideOut() {
        let lessons = [
            lesson("Fractions", at: minutes(9), children: [simma]),
            lesson("Verbs", at: minutes(10), children: [simma])
        ]
        let out = TimetableChangeSnapshot(day: Support.monday, kind: .out, laneID: Support.guide.id)
        let day = resolve(lessons, changes: [out])
        #expect(twoInHalf(day).isEmpty)
        #expect(day.warnings == [.guideOut(lessonCount: 2)])
    }

    @Test("A child named twice in one lesson, or the same lesson listed twice, counts once")
    func duplicatesCountOnce() {
        let fractions = lesson("Fractions", at: minutes(9), children: [simma, simma.lowercased()])
        #expect(twoInHalf(resolve([fractions, fractions])).isEmpty)
    }

    // MARK: - Whole-class lessons (Danny, 2026-12-16: "No, small groups still fit")

    @Test("A whole-class lesson isn't one of a child's two in a half; two small groups still warn")
    func wholeClassDoesntCount() {
        let teen = UUID().uuidString
        let line: Set<String> = [simma.uppercased(), noa.uppercased()]
        // Gasses for the whole class (an adolescent along doesn't change that), then Verbs for Simma.
        let gasses = lesson(
            "Gasses", at: minutes(15, 15), half: .afternoon, children: [simma, noa.lowercased(), teen]
        )
        let verbs = lesson("Verbs", at: nil, half: .afternoon, order: 1, children: [simma])
        #expect(twoInHalf(resolve([gasses, verbs], wholeClass: line)).isEmpty)

        let maps = lesson("Maps", at: nil, half: .afternoon, order: 2, children: [simma])
        let warnings = twoInHalf(resolve([gasses, verbs, maps], wholeClass: line))
        #expect(warnings.count == 1)
        #expect(warnings.first?.text(name: { _ in "Simma Z" })
            == "Simma Z has two lessons this afternoon: Verbs and Maps.")

        // With no class line (the Assistant) every lesson counts, as before.
        #expect(twoInHalf(resolve([gasses, verbs])).count == 1)
        // A lesson for part of the class is a small group.
        let part = lesson("Gasses", at: minutes(15, 15), half: .afternoon, children: [simma])
        #expect(twoInHalf(resolve([part, verbs], wholeClass: line)).count == 1)
    }

    @Test("The class line is the enrolled upper children: not adolescents, not those who have left")
    func classLineReadsTheRoster() throws {
        let ctx = try CoreDataTestHelpers.makeContext()
        let upper = CoreDataTestHelpers.seedStudent(in: ctx, level: .upper)
        upper.id = UUID()
        for (level, status) in [(CDStudent.Level.adolescent, CDStudent.EnrollmentStatus.enrolled),
                                (.lower, .enrolled), (.upper, .withdrawn)] {
            CoreDataTestHelpers.seedStudent(in: ctx, level: level, enrollmentStatus: status).id = UUID()
        }
        let id = try #require(upper.id)
        #expect(ScheduleLessonPlan.classLine(in: ctx) == [id.uuidString.uppercased()])
    }
}
