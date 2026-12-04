// StudentLearning.swift
// What the Learning tab of a child's page says (students essentials
// 2026-12-03, item 17): every strand (a lesson sequence) with a square per
// lesson and a line on what's next, and the lessons she was given. One view
// in place of Progress, Past Learning, the Three-Year View and the year plan
// calendar.
//
// Nothing here is a new rule. A square's state is the Class Grid's rung for
// her on that lesson (`ClassGridEngine.cells(for:input:)`, the ladder every
// progress screen climbs): a mastery mark is Mastered; presented, practicing
// or reviewing is Given; anything lower is Not yet. Up next is the strand's
// first lesson not given, as `SequenceStanding.nextLesson` reads it, or her
// Up next pick when the line has one in the strand. Overdue is the Overview's
// rule (`StudentAreaStrip.overdueSchoolDays`) on one strand.

import Foundation

// MARK: - Scope

/// The tab's toggle: this school year, or her whole three-year cycle.
enum LearningScope: String, CaseIterable, Identifiable, Sendable {
    case thisYear
    case allYears

    var id: String { rawValue }

    var label: String {
        switch self {
        case .thisYear: "This year"
        case .allYears: "All 3 years"
        }
    }
}

// MARK: - Steps

/// One square of a strand.
enum LearningStepState: Sendable, Hashable {
    case mastered
    /// Given and not mastered: presented, practicing or reviewing.
    case given
    /// The strand's next lesson.
    case upNext
    case notYet

    /// The square for her rung on a lesson; Up next is decided by the strand.
    init(rung: ChecklistDisplayStatus) {
        switch rung {
        case .mastered: self = .mastered
        case .presented, .practicing, .reviewing: self = .given
        case .notReady, .ready, .planned: self = .notYet
        }
    }

    var legend: String {
        switch self {
        case .mastered: "Mastered"
        case .given: "Given, practicing"
        case .upNext: "Up next"
        case .notYet: "Not yet"
        }
    }
}

struct LearningStep: Identifiable, Hashable, Sendable {
    let lessonID: UUID
    let name: String
    let state: LearningStepState

    var id: UUID { lessonID }
}

// MARK: - Strands

/// One lesson sequence for her: its squares and the line under them.
struct LearningStrand: Identifiable, Hashable, Sendable {

    /// What the line under the squares says, first that applies: every
    /// lesson mastered; overdue; the next lesson is her Up next pick; a
    /// lesson she is practicing with a follow-up open on it ("watching");
    /// the next lesson; the lesson she is practicing; not started.
    enum Status: Hashable, Sendable {
        case notStarted
        case allMastered
        case overdue(next: String, schoolDays: Int, inLine: Bool)
        case next(String, inLine: Bool)
        /// The latest lesson given and not mastered, with her open follow-up on it.
        case practicing(String, followUp: PresentationFollowUpAction?)
    }

    let area: String
    let sequence: String
    let steps: [LearningStep]
    let status: Status
    /// Her last lesson in the strand, when one carries a date.
    let lastGiven: Date?
    /// The latest record of any kind on the strand's lessons.
    let lastActivity: Date?
    /// Her Up next pick is one of the strand's lessons.
    let holdsUpNextPick: Bool

    var id: String { ClassGridEngine.sequenceKey(area: area, sequence: sequence) }

    var masteredCount: Int { steps.filter { $0.state == .mastered }.count }
    var practicingCount: Int { steps.filter { $0.state == .given }.count }
    var isStarted: Bool { steps.contains { $0.state == .mastered || $0.state == .given } }
    var isFinished: Bool { !steps.isEmpty && masteredCount == steps.count }

    var isOverdue: Bool {
        if case .overdue = status { return true }
        return false
    }

    /// "Next: equivalence · in the line", without the warning sign the view
    /// draws in front of an overdue line.
    var line: String {
        switch status {
        case .notStarted:
            return "Not started"
        case .allMastered:
            return "All \(steps.count) mastered"
        case .overdue(let next, let days, let inLine):
            let since = "\(days) school \(days == 1 ? "day" : "days") since last"
            return (["Next: \(next)", since] + (inLine ? ["in the line"] : [])).joined(separator: " · ")
        case .next(let next, let inLine):
            return inLine ? "Next: \(next) · in the line" : "Next: \(next)"
        case .practicing(let name, let followUp):
            let suffix = followUp.map { " · " + Self.followUpWord($0) } ?? ""
            return "Practicing \(name)\(suffix)"
        }
    }

    /// "Fractions, Math: 4 of 9 mastered, 2 practicing. Next: equivalence."
    var accessibilityLabel: String {
        var counts = "\(masteredCount) of \(steps.count) mastered"
        if practicingCount > 0 { counts += ", \(practicingCount) practicing" }
        let said: String
        switch status {
        case .notStarted:
            said = "Not started."
        case .allMastered:
            said = "Every lesson mastered."
        case .overdue(let next, let days, let inLine):
            said = "Overdue. Next: \(next), \(days) school \(days == 1 ? "day" : "days") since the last lesson"
                + (inLine ? ", in the line." : ".")
        case .next(let next, let inLine):
            said = "Next: \(next)" + (inLine ? ", in the line." : ".")
        case .practicing(let name, let followUp):
            said = "Practicing \(name)" + (followUp.map { ", " + Self.followUpWord($0) } ?? "") + "."
        }
        return "\(sequence), \(area): \(counts). \(said)"
    }

    /// The follow-up the guide set on her presentation, as a word or two.
    static func followUpWord(_ action: PresentationFollowUpAction) -> String {
        switch action {
        case .watchWork: "watching"
        case .checkWork: "check work"
        case .planSupport: "plan support"
        case .planNextPresentation: "plan next"
        }
    }
}

// MARK: - Lessons given

/// A lesson she was given, for Recent lessons and All past lessons.
struct LearningGivenLesson: Identifiable, Hashable, Sendable {
    /// The presentation's id.
    let id: UUID
    let lessonID: UUID
    let name: String
    let area: String
    /// Nil for a lesson marked "previously presented" without a date.
    let date: Date?
    /// Children on the presentation, her included.
    let groupSize: Int

    /// "Math · Dec 2 · group of 4".
    func detail(today: Date = Date(), calendar: Calendar = AppCalendar.shared) -> String {
        var parts: [String] = []
        if !area.isEmpty { parts.append(area) }
        if let date {
            let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: today)
            parts.append(sameYear
                ? date.formatted(.dateTime.month(.abbreviated).day())
                : date.formatted(.dateTime.month(.abbreviated).day().year()))
        } else {
            parts.append("no date on file")
        }
        parts.append(groupSize > 1 ? "group of \(groupSize)" : "one-on-one")
        return parts.joined(separator: " · ")
    }
}

// MARK: - The tab's content

/// Everything the Learning tab draws, for both scopes; `strands(in:)` and
/// `given(in:)` pick what the toggle shows.
struct StudentLearningSummary: Sendable, Equatable {
    /// Every strand of the catalog, areas and strands in the Lessons
    /// screen's saved order.
    var strands: [LearningStrand] = []
    /// Every lesson given to her, newest first, undated ones last.
    var given: [LearningGivenLesson] = []
    /// This school year and her three-year cycle, as `[start, end)`.
    var thisYear: DateRange
    var cycle: DateRange

    /// The toggle picks strands; it never changes a square (a lesson
    /// mastered last year is still mastered). This year: a strand with a
    /// record this year, one she is in the middle of, or the one holding her
    /// Up next pick. All 3 years: every strand.
    func strands(in scope: LearningScope) -> [LearningStrand] {
        switch scope {
        case .allYears:
            return strands
        case .thisYear:
            return strands.filter { strand in
                strand.holdsUpNextPick
                    || (strand.isStarted && !strand.isFinished)
                    || strand.lastActivity.map(thisYear.contains) == true
            }
        }
    }

    /// The lessons given this school year, or in her cycle, newest first.
    func given(in scope: LearningScope) -> [LearningGivenLesson] {
        let range = scope == .thisYear ? thisYear : cycle
        return given.filter { $0.date.map(range.contains) == true }
    }
}

// MARK: - Building

/// Builds the summary from one child's cells. Pure apart from the saved
/// area and strand order, so the rules are tested without a store.
enum StudentLearningBuilder {

    struct Input {
        var lessons: [CurriculumLessonRef]
        /// Her cells by lesson (`ClassGridEngine.cells(for:input:)`).
        var cells: [UUID: CurriculumCell]
        /// Her given presentations.
        var presentations: [CurriculumPresentationRef]
        /// Her Up next pick from the line ("in the line"), if any.
        var upNextLessonID: UUID?
        /// Her open follow-ups (`hasOpenFollowUp`), by lesson.
        var followUps: [UUID: PresentationFollowUpAction] = [:]
        var thisYear: DateRange
        var cycle: DateRange
        /// The strand records' order by area (`CurriculumMapLoader`), so her
        /// strands follow the library's order.
        var strandPlaces: [String: [StrandPlace]] = [:]
    }

    /// - Parameter schoolDaysSince: school days from a lesson's day to today,
    ///   as the Overview counts them (`schoolDaysBetween(start:end:)`).
    static func summary(_ input: Input, schoolDaysSince: (Date) -> Int) -> StudentLearningSummary {
        StudentLearningSummary(
            strands: strands(input, schoolDaysSince: schoolDaysSince),
            given: given(input),
            thisYear: input.thisYear,
            cycle: input.cycle
        )
    }

    static func strands(_ input: Input, schoolDaysSince: (Date) -> Int) -> [LearningStrand] {
        var bySequence: [String: [CurriculumLessonRef]] = [:]
        var areaNames: [String: String] = [:]
        var sequenceNames: [String: [String: String]] = [:]
        for lesson in input.lessons {
            let area = lesson.area.trimmed()
            let sequence = lesson.sequence.trimmed()
            guard !area.isEmpty, !sequence.isEmpty else { continue }
            let areaKey = ClassGridEngine.filingKey(area)
            let sequenceKey = ClassGridEngine.sequenceKey(area: area, sequence: sequence)
            bySequence[sequenceKey, default: []].append(lesson)
            areaNames[areaKey] = areaNames[areaKey] ?? area
            sequenceNames[areaKey, default: [:]][sequenceKey] = sequenceNames[areaKey]?[sequenceKey] ?? sequence
        }

        let areas = FilterOrderStore.loadAreaOrder(existing: sortedNames(Array(areaNames.values)))
        var result: [LearningStrand] = []
        for area in areas {
            let areaKey = ClassGridEngine.filingKey(area)
            guard let names = sequenceNames[areaKey] else { continue }
            let sequences = FilterOrderStore.loadSequenceOrder(
                for: area, existing: sortedNames(Array(names.values)),
                strands: input.strandPlaces[StrandService.areaKey(area)]
            )
            for sequence in sequences {
                let key = ClassGridEngine.sequenceKey(area: area, sequence: sequence)
                guard let lessons = bySequence[key] else { continue }
                result.append(strand(
                    area: area, sequence: sequence, lessons: lessons.sorted(by: ClassGridEngine.precedes),
                    input: input, schoolDaysSince: schoolDaysSince
                ))
            }
        }
        return result
    }

    /// One strand: each lesson's square from her rung, then the next lesson
    /// and the line.
    static func strand(
        area: String,
        sequence: String,
        lessons: [CurriculumLessonRef],
        input: Input,
        schoolDaysSince: (Date) -> Int
    ) -> LearningStrand {
        var states = lessons.map { LearningStepState(rung: input.cells[$0.id]?.state ?? .notReady) }
        let isStarted = states.contains { $0 != .notYet }
        let pickIndex = input.upNextLessonID.flatMap { pick in lessons.firstIndex { $0.id == pick } }
        // Her pick, when the line has one here she hasn't been given; else,
        // once she has started, the first lesson she hasn't been given.
        let nextIndex: Int? = {
            if let pickIndex, states[pickIndex] == .notYet { return pickIndex }
            guard isStarted else { return nil }
            return states.firstIndex(of: .notYet)
        }()
        if let nextIndex { states[nextIndex] = .upNext }
        let steps = zip(lessons, states).map { LearningStep(lessonID: $0.id, name: $0.name, state: $1) }

        let cells = lessons.compactMap { input.cells[$0.id] }
        let lastGiven = cells.compactMap(\.lastPresented).max()
        let lastActivity = cells.compactMap(\.lastActivity).max()
        let inLine = nextIndex != nil && nextIndex == pickIndex
        // The latest lesson given and not mastered.
        let practicing = states.lastIndex(of: .given).map { lessons[$0] }
        // Overdue: started, the next lesson not given, and five school days
        // since her last lesson in the strand. An undated lesson can't be,
        // nor a strand last given in an earlier school year: that one is
        // resting, not overdue, and flagging it lit up every old strand.
        let overdueDays: Int? = {
            guard isStarted, nextIndex != nil, let lastGiven,
                  input.thisYear.contains(lastGiven) else { return nil }
            let days = schoolDaysSince(lastGiven)
            return days >= StudentAreaStrip.overdueSchoolDays ? days : nil
        }()

        let status: LearningStrand.Status
        if steps.allSatisfy({ $0.state == .mastered }) {
            status = .allMastered
        } else if let nextIndex, let overdueDays {
            status = .overdue(next: lessons[nextIndex].name, schoolDays: overdueDays, inLine: inLine)
        } else if let nextIndex, inLine {
            status = .next(lessons[nextIndex].name, inLine: true)
        } else if let practicing, let followUp = input.followUps[practicing.id] {
            status = .practicing(practicing.name, followUp: followUp)
        } else if let nextIndex {
            status = .next(lessons[nextIndex].name, inLine: false)
        } else if let practicing {
            status = .practicing(practicing.name, followUp: nil)
        } else {
            status = .notStarted
        }

        return LearningStrand(
            area: area, sequence: sequence, steps: steps, status: status,
            lastGiven: lastGiven, lastActivity: lastActivity, holdsUpNextPick: pickIndex != nil
        )
    }

    /// Her given presentations, newest first and undated last, with the
    /// lesson's name and area.
    static func given(_ input: Input) -> [LearningGivenLesson] {
        let lessons = Dictionary(input.lessons.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return input.presentations
            .compactMap { presentation -> LearningGivenLesson? in
                guard let lesson = lessons[presentation.lessonID] else { return nil }
                return LearningGivenLesson(
                    id: presentation.id, lessonID: lesson.id, name: lesson.name, area: lesson.area,
                    date: presentation.presentedAt, groupSize: max(1, Set(presentation.studentIDs).count)
                )
            }
            .sorted { lhs, rhs in
                switch (lhs.date, rhs.date) {
                case let (left?, right?): left > right
                case (.some, nil): true
                case (nil, .some): false
                case (nil, nil): lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                }
            }
    }

    private static func sortedNames(_ names: [String]) -> [String] {
        names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
}
