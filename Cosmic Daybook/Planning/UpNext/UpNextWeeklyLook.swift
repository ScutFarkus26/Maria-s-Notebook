//
//  UpNextWeeklyLook.swift
//  Cosmic Daybook
//
//  The weekly look (plan "Lessons essentials", step 6, board 4), in the Up
//  next week grid rather than a screen of its own:
//
//  - Days since: each child against each subject, the school days since her
//    last lesson in it. A whole-class lesson counts, since it is on her
//    record like any other.
//  - Practice older than three weeks, still open, with Still going / Done /
//    Mastered.
//  - "Mastered?": open practice on a lesson she has since moved past in its
//    strand, with Not yet (a Still going, which quiets it for a week) and
//    Mastered.
//
//  It reads; the answers go through `LessonRecorder.settle`.
//

import CoreData
import Foundation

@MainActor
enum UpNextWeeklyLook {

    /// One piece of open practice to look at.
    struct Practice: Identifiable, Hashable {
        var id: String { workObjectID.uriRepresentation().absoluteString }
        let workObjectID: NSManagedObjectID
        let childName: String
        let title: String
        /// Whole weeks since it was set.
        let weeks: Int
        /// The later lesson in the strand she has had, for "Mastered?".
        var movedOnTo: String?

        /// "Maya S · Bead Frame practice · 4 weeks"
        var line: String {
            "\(childName) · \(title) · " + (weeks == 1 ? "1 week" : "\(weeks) weeks")
        }

        /// "Maya S · Bead Frame practice · since had Checkerboard"
        var masteredLine: String {
            "\(childName) · \(title)" + (movedOnTo.map { " · since had \($0)" } ?? "")
        }
    }

    struct PracticeLists: Equatable {
        var old: [Practice] = []
        var masteredQuestions: [Practice] = []
    }

    /// Practice open this long is "older than three weeks".
    static let oldAfterDays = 21
    /// An answer (Still going, Not yet) quiets a row for this long.
    static let quietDays = 7
    /// How far back Days since looks, in calendar days (about six school
    /// weeks); older than that shows "Over N days".
    static let lookBackDays = 42

    // MARK: - Days since

    /// School days since `child`'s last lesson in `subject`: 0 when she had
    /// one today, nil when none falls in `schoolDays` (the school days before
    /// today, oldest first: `schoolDays(before:context:)`, which looks further
    /// back than the line's own few days in `UpNextInput.pastSchoolDays`).
    static func daysSince(
        child: String, subject: UpNextSubject, input: UpNextInput, schoolDays: [Date]
    ) -> Int? {
        let days = (input.given[child] ?? [:]).flatMap { lessonID, days in
            input.lessons[lessonID]?.subject == subject ? days : []
        }
        guard let latest = days.max() else { return nil }
        if latest >= input.today { return 0 }
        guard let first = schoolDays.first, latest >= first else { return nil }
        return schoolDays.filter { $0 >= latest }.count
    }

    /// The school days in the `lookBackDays` before `today`, oldest first,
    /// read with one pair of fetches (`SchoolDayChecker.nonSchoolDaySet`).
    static func schoolDays(before today: Date, context: NSManagedObjectContext) -> [Date] {
        let calendar = AppCalendar.shared
        let end = calendar.startOfDay(for: today)
        guard let start = calendar.date(byAdding: .day, value: -lookBackDays, to: end) else { return [] }
        let off = SchoolDayChecker.nonSchoolDaySet(in: start..<end, using: context, calendar: calendar)
        var days: [Date] = []
        var cursor = start
        while cursor < end {
            if !off.contains(cursor) { days.append(cursor) }
            cursor = AppCalendar.dayStart(after: cursor, calendar: calendar)
        }
        return days
    }

    // MARK: - Practice

    /// Open practice for the line's children: the old list, and the ones
    /// she has moved past (which aren't also listed as old).
    static func practice(
        input: UpNextInput, now: Date = Date(), context: NSManagedObjectContext
    ) -> PracticeLists {
        let names = Dictionary(input.children.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let request = CDFetchRequest(CDWorkModel.self)
        request.predicate = NSPredicate(format: "studentID IN %@ AND completedAt == nil", Array(names.keys))
        let calendar = AppCalendar.shared
        let today = calendar.startOfDay(for: now)
        let quietSince = calendar.date(byAdding: .day, value: -quietDays, to: today) ?? today
        var lists = PracticeLists()
        for work in context.safeFetch(request) {
            guard !work.isDeleted, work.status.isOpen, work.displayKind == .practiceLesson,
                  let name = names[work.studentID] else { continue }
            if let touched = work.lastTouchedAt, touched >= quietSince { continue }
            let set = calendar.startOfDay(for: work.assignedAt ?? work.createdAt ?? now)
            let days = calendar.dateComponents([.day], from: set, to: today).day ?? 0
            var item = Practice(
                workObjectID: work.objectID, childName: name,
                title: work.title.isEmpty ? (input.lessons[work.lessonID]?.name ?? "Practice") : work.title,
                weeks: max(0, days / 7)
            )
            if let later = laterLessonHad(after: work.lessonID, child: work.studentID, input: input) {
                item.movedOnTo = later
                lists.masteredQuestions.append(item)
            } else if days >= oldAfterDays {
                lists.old.append(item)
            }
        }
        lists.old.sort { ($0.weeks, $1.childName) > ($1.weeks, $0.childName) }
        lists.masteredQuestions.sort { $0.childName < $1.childName }
        return lists
    }

    /// The name of the latest lesson after `lessonID` in its strand that
    /// `child` has been given, or nil.
    private static func laterLessonHad(after lessonID: String, child: String, input: UpNextInput) -> String? {
        guard let lesson = input.lessons[lessonID], let ids = input.strandLessons[lesson.strand],
              let index = ids.firstIndex(of: lessonID) else { return nil }
        let had = input.given[child] ?? [:]
        return ids[(index + 1)...].last { had[$0] != nil }.flatMap { input.lessons[$0]?.name }
    }
}
