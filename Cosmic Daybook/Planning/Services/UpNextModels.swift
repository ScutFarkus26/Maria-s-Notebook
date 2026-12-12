//
//  UpNextModels.swift
//  Cosmic Daybook
//
//  The values the Up next line is planned from and planned into (trial,
//  docs/Plans/Plan - Up next lesson line.md).
//
//  Up next picks each school day's lessons by itself: every upper elementary
//  child gets one lesson a day, and each of the five subjects once over the
//  last five school days, from her current strand in that subject. The engine
//  (`UpNextEngine`) is pure: it reads these plain values and returns the day's
//  picks, a preview of the rest of the week and the week grid. The loader
//  turns the notebook into an `UpNextInput`; only today's picks are ever
//  written, as ordinary planned presentations.
//

import Foundation

/// The five subjects every child rotates through.
nonisolated enum UpNextSubject: String, CaseIterable, Sendable, Codable, Hashable, Comparable {
    case math, geometry, language, biology, geography

    /// "Math", "Geometry", … : also the library area the subject's lessons are filed under.
    var title: String {
        switch self {
        case .math: "Math"
        case .geometry: "Geometry"
        case .language: "Language"
        case .biology: "Biology"
        case .geography: "Geography"
        }
    }

    /// The library areas a strand in this subject may come from. History
    /// fills a Geography or Biology slot (Danny, 2026-11-28).
    var areas: [String] {
        switch self {
        case .biology: ["Biology", UpNextSubject.historyArea]
        case .geography: ["Geography", UpNextSubject.historyArea]
        default: [title]
        }
    }

    static let historyArea = "History"

    /// The subjects Up next plans for the adolescents (Danny, 2026-12-11:
    /// "Math and Geometry for now").
    static let adolescentSubjects: Set<UpNextSubject> = [.math, .geometry]

    /// The subject a lesson filed under `area` counts as. History counts as
    /// either Geography or Biology, so it has no single subject: nil.
    static func subject(forArea area: String) -> UpNextSubject? {
        let trimmed = area.trimmingCharacters(in: .whitespacesAndNewlines)
        return allCases.first { $0.title.caseInsensitiveCompare(trimmed) == .orderedSame }
    }

    static func isHistory(_ area: String) -> Bool {
        area.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(historyArea) == .orderedSame
    }

    /// The subject a strand filed under `area` fills when it is whole class
    /// for now: its area's, or Geography for History.
    static func strandSubject(forArea area: String) -> UpNextSubject? {
        subject(forArea: area) ?? (isHistory(area) ? .geography : nil)
    }

    private var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    static func < (lhs: UpNextSubject, rhs: UpNextSubject) -> Bool { lhs.order < rhs.order }
}

/// Morning or afternoon.
nonisolated enum UpNextHalf: String, Sendable, Codable, Hashable, CaseIterable {
    case morning, afternoon

    var title: String { self == .morning ? "Morning" : "Afternoon" }
    var other: UpNextHalf { self == .morning ? .afternoon : .morning }
}

/// One area + sequence: a strand a child works through in order.
nonisolated struct UpNextStrand: Sendable, Hashable, Codable, Comparable {
    let area: String
    let sequence: String

    init(area: String, sequence: String) {
        self.area = area.trimmingCharacters(in: .whitespacesAndNewlines)
        self.sequence = sequence.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Case-insensitive, as the library matches sub-areas.
    var key: String { "\(area.lowercased())|\(sequence.lowercased())" }

    static func == (lhs: UpNextStrand, rhs: UpNextStrand) -> Bool { lhs.key == rhs.key }
    func hash(into hasher: inout Hasher) { hasher.combine(key) }
    static func < (lhs: UpNextStrand, rhs: UpNextStrand) -> Bool { lhs.key < rhs.key }
}

/// How a subject is planned (Danny, 2026-11-30).
nonisolated enum UpNextMode: String, Sendable, Codable, Hashable, CaseIterable {
    /// Each child's current strand, the next lesson in it (Math, Geometry).
    case inOrder
    /// Given to the class or big groups and just recorded: not planned per
    /// child, not in the rotation, taking no child's day
    /// (Biology, Geography and the History that fills them).
    case wholeClass
    /// No fixed order: a lesson joins her rotation once it is marked ready
    /// for her (Language). Nothing ready, nothing asked.
    case whenReady

    var title: String {
        switch self {
        case .inOrder: "In order"
        case .wholeClass: "Whole class"
        case .whenReady: "When ready"
        }
    }

    /// What it means, for Settings.
    var explanation: String {
        switch self {
        case .inOrder: "Each child follows her strand; Up next gives the next lesson in it."
        case .wholeClass: "Given to the class or big groups. Up next doesn't plan it."
        case .whenReady: "Mark a lesson ready for a child; it then takes its turn with her other subjects."
        }
    }

    static func standard(for subject: UpNextSubject) -> UpNextMode {
        switch subject {
        case .math, .geometry: .inOrder
        case .language: .whenReady
        case .biology, .geography: .wholeClass
        }
    }
}

/// The settings Danny can change (Settings › Up next).
nonisolated struct UpNextSettings: Sendable, Equatable, Codable {
    /// The largest group, unless the lesson is marked Big group OK.
    var largestGroup = 5
    /// How many school days a lone child is held for others to catch up.
    var waitForGroupDays = 2
    /// How many times a group may be moved a day for a missing child.
    var postpones = 2
    /// Not ready this many times on one lesson raises a question.
    var notReadyFlag = 2
    /// How each subject is planned; a subject missing here uses its standard mode.
    var modes: [UpNextSubject: UpNextMode] = [:]

    func mode(_ subject: UpNextSubject) -> UpNextMode { modes[subject] ?? .standard(for: subject) }

    static let standard = UpNextSettings()
}

/// One lesson the engine may pick.
nonisolated struct UpNextLesson: Sendable, Hashable {
    let id: String
    let name: String
    let strand: UpNextStrand

    /// The subject it counts as: its area's, or nil for a History lesson
    /// (which counts as Geography or Biology, see `UpNextPlan.countsAs`).
    var subject: UpNextSubject? { UpNextSubject.subject(forArea: strand.area) }
}

/// A planned presentation already on the calendar for a day.
nonisolated struct UpNextPlan: Sendable, Hashable {
    /// The planned presentation's id (`CDLessonAssignment.id`).
    let id: String
    let lessonID: String
    let day: Date
    let children: [String]
    /// When the plan carries a time, its half.
    var half: UpNextHalf?
    /// Danny's own plan (an "aim for" lesson). False for one Up next wrote
    /// itself this morning.
    var isTarget = true
    /// The subject it covers for its children. Nil means the lesson's own
    /// subject; a History lesson with none set covers Geography.
    var countsAs: UpNextSubject?
}

nonisolated struct UpNextChild: Sendable, Hashable {
    let id: String
    let name: String
    /// An adolescent: planned in `UpNextSubject.adolescentSubjects` only, and
    /// only on a day with the guide's turn in the adolescent room.
    var isAdolescent = false
}

/// Everything the engine reads. Days are start-of-day dates in the
/// classroom's calendar.
nonisolated struct UpNextInput: Sendable {
    var today: Date
    /// The school days before today, oldest first: at least four, for the
    /// week grid and holds.
    var pastSchoolDays: [Date]
    /// The school days after today to preview, in order.
    var upcomingSchoolDays: [Date]
    var children: [UpNextChild]
    var lessons: [String: UpNextLesson]
    /// Each strand's lessons in order, teacher notes already left out.
    var strandLessons: [UpNextStrand: [String]]
    /// lesson → its prerequisite lessons that are in the line's library
    /// (`CDLesson.prerequisiteLessonIDs`): a lesson isn't offered until she
    /// has had them, and Pick a strand greys out strands waiting on one.
    var prerequisites: [String: [String]] = [:]
    /// Each strand's place among its area's strands, in album order
    /// (`UpNextLoader+AlbumOrder`). Only Pick a strand reads it; a strand
    /// missing here goes after the placed ones, by name.
    var strandOrder: [UpNextStrand: Int] = [:]
    /// Each child's current strands per subject (Danny's pick, else the strand
    /// of her latest lesson in it this school year). Usually one; Danny may keep
    /// two in Math or Language. A subject with none is skipped until he picks.
    var currentStrands: [String: [UpNextSubject: [UpNextStrand]]]
    /// child → lesson → the days she was given it (empty: an undated mark).
    var given: [String: [String: [Date]]]
    /// Open plans dated today or later.
    var plans: [UpNextPlan] = []
    /// Open plans dated before today that were never recorded.
    var unrecordedPlans: [UpNextPlan] = []
    /// Children absent, by day (only today is known).
    var absent: [Date: Set<String>] = [:]
    /// Children with a co-teacher, by day and half.
    var away: [Date: [UpNextHalf: Set<String>]] = [:]
    /// Children Danny skipped today ("Not today").
    var notToday: Set<String> = []
    /// child → subjects Danny is resting for a while (after Not ready twice):
    /// no lesson in them, and no "Pick strand".
    var resting: [String: Set<UpNextSubject>] = [:]
    /// child → lesson → the days she was marked Not ready on it. Marked today,
    /// she is off it for the day; marked earlier, she is first in line for it.
    var notReady: [String: [String: [Date]]] = [:]
    /// "child|lesson" → the day a lone child was first held for a group.
    var heldSince: [String: Date] = [:]
    /// "lesson|children" → the days that group was moved a day.
    var postponed: [String: [Date]] = [:]
    /// Today's picks are already on the calendar (the morning write ran): today
    /// is what the calendar holds, and nothing is added to it.
    var todayWritten = false
    /// The adolescents' lessons Danny has on the calendar outside the line's
    /// library, by day: counted in Today's summary only.
    var otherLessons: [Date: Int] = [:]
    /// child → lessons marked ready for her: open plans of them with no date
    /// (the Inbox). Only "When ready" subjects read it.
    var ready: [String: Set<String>] = [:]
    /// Strands switched to "Whole class for now" (`CDStrand.wholeClassForNow`):
    /// each one's next lesson is one card for every child who hasn't had it.
    var wholeClassStrands: Set<UpNextStrand> = []
    /// The days the guide has a turn in the adolescent room: the only days
    /// an adolescent is picked.
    var adolescentTurnDays: Set<Date> = []
    var settings = UpNextSettings.standard
}

// MARK: - What the engine returns

/// One lesson on one day, for one group.
nonisolated struct UpNextPick: Sendable, Hashable, Identifiable {
    var id: String { "\(lessonID)|\(children.joined(separator: ","))" }

    let lessonID: String
    let subject: UpNextSubject
    var children: [String]
    var half: UpNextHalf = .morning
    /// Danny's own plan rather than the engine's pick.
    var isTarget = false
    /// Already recorded as given today.
    var isGiven = false
    /// One card for the class: the next lesson of a strand switched to
    /// "Whole class for now", for every child here who hasn't had it.
    var isWholeClass = false
    /// A child's second lesson of the day: after everyone's first on the list.
    var isSecond = false
    /// The plan already on the calendar for it, when there is one.
    var planID: String?
    /// Plain lines to show on the card: suggestions, never changes.
    var notes: [String] = []
}

/// A suggestion or question the line raises for Danny.
nonisolated struct UpNextFlag: Sendable, Hashable, Identifiable {
    enum Kind: String, Sendable, Hashable {
        /// Not ready on the same lesson `notReadyFlag` times.
        case notReadyAgain
        /// Missing today, and no other group is coming for the lesson.
        case oneOnOne
    }

    var id: String { "\(kind.rawValue)|\(childID)|\(lessonID)" }

    let kind: Kind
    let childID: String
    let lessonID: String
}

/// One planned day.
nonisolated struct UpNextDay: Sendable, Hashable {
    let day: Date
    var picks: [UpNextPick] = []
    /// Children due today who were cut by the group size or a hold: first
    /// in line on the next school day.
    var firstInLineNext: [String] = []
    /// Lone children held for a group to catch up: "child|lesson" keys.
    var held: [String] = []
    /// Groups moved a day for a missing child: "lesson|children" keys.
    var postponed: [String] = []

    func picks(in half: UpNextHalf) -> [UpNextPick] { picks.filter { $0.half == half } }
}

/// One cell of the week grid: a child in a subject over the window.
nonisolated enum UpNextGridCell: Sendable, Hashable {
    /// Given on this day, inside the window.
    case given(Date)
    /// On today's line.
    case today
    /// Planned for a later day of the preview.
    case preview(Date)
    /// Planned for this earlier day and never recorded.
    case notRecorded(Date)
    /// No strand, or her strand is finished: Danny picks the next one.
    case pickStrand
    /// Due, but not reached by the preview.
    case waiting
    /// A "When ready" subject with nothing marked ready for her.
    case nothingReady
    /// A "Whole class" subject: not planned per child.
    case wholeClass
    /// A subject Up next doesn't plan for her (an adolescent's Language,
    /// Biology and Geography).
    case notPlanned
}

nonisolated struct UpNextResult: Sendable {
    var today: UpNextDay
    var preview: [UpNextDay]
    /// child → subject → cell.
    var grid: [String: [UpNextSubject: UpNextGridCell]]
    /// subject → children with no strand to take a lesson from.
    var noStrand: [UpNextSubject: [String]]
    var flags: [UpNextFlag]
}
