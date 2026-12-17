//
//  LessonSweep.swift
//  Cosmic Daybook
//
//  The end-of-day sweep (plan "Lessons essentials", step 4, board 3): every
//  plan on today or an earlier school day that was never answered, grouped by
//  day, with no cap. Each one gets one of two answers:
//
//  - "Given, all had it" records it on its planned day for everyone who was
//    there that day (`LessonRecorder`, outcome Had it). When attendance marks
//    someone absent that day the button reads "Given…" and opens the Given
//    sheet set to that day instead.
//  - "Back to Next up" takes the date off: the plan stays, undated, waiting
//    with its children (Next up). It is never closed or deleted.
//
//  It replaces Up next's "Given or not?" (three rows, then "Show more"; its
//  Given skipped attendance and outcomes). Nothing here happens without a tap.
//

import CoreData
import Foundation

@MainActor
enum LessonSweep {

    /// One unanswered plan.
    struct Row: Identifiable, Hashable {
        var id: String { objectID.uriRepresentation().absoluteString }
        let objectID: NSManagedObjectID
        let lessonName: String
        let day: Date
        /// "Noa, Eli, Shira"
        let childNames: String
        /// The children attendance marks absent on `day`, by name.
        let absentNames: [String]

        /// "all here", "Micah absent"
        var attendanceLine: String {
            guard !absentNames.isEmpty else { return "all here" }
            return "\(PresentationSessionSummary.list(absentNames)) absent"
        }

        /// A Math or Language lesson, or one a child wasn't ready for: Finish
        /// opens the "How did it go?" sheet (plan "Giving a lesson", step 7).
        var asksFirst = false

        /// One tap records everyone, only when nobody was absent and the
        /// lesson needs nothing asked.
        var givesInOneTap: Bool { absentNames.isEmpty && !asksFirst }
    }

    /// One day's rows.
    struct Day: Identifiable, Hashable {
        var id: Date { day }
        let day: Date
        let rows: [Row]
    }

    /// How far back the sweep looks: a plan older than this is left to the
    /// week calendar and Claude's `unrecorded` read.
    static let lookBackDays = 120

    /// Every unanswered plan dated today or earlier (back `lookBackDays`):
    /// not given, naming a child. A plan Danny already answered "Not given"
    /// in Up next's old "Given or not?" (`UpNextLedger.notGivenPlans`, nil
    /// reads the synced ledger) counts as answered and stays out.
    static func unanswered(
        today: Date, notGiven: Set<String>? = nil, context: NSManagedObjectContext
    ) -> [CDLessonAssignment] {
        let answered = notGiven ?? UpNextLedger.synced.withRecords(in: context).notGivenPlans
        let calendar = AppCalendar.shared
        let start = calendar.startOfDay(for: today)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start),
              let from = calendar.date(byAdding: .day, value: -lookBackDays, to: start) else { return [] }
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(
            format: "scheduledFor >= %@ AND scheduledFor < %@", from as NSDate, end as NSDate
        )
        request.sortDescriptors = [NSSortDescriptor(keyPath: \CDLessonAssignment.scheduledFor, ascending: true)]
        return context.safeFetch(request).filter {
            !$0.isDeleted && !$0.isGiven && !$0.resolvedStudentIDs.isEmpty && $0.scheduledFor != nil
                && !answered.contains($0.id?.uuidString ?? "")
        }
    }

    /// `unanswered`, grouped by day, the latest day first. With
    /// `includesToday` false only earlier days' plans are listed: before
    /// the end of the day (`TodaySweepCount.countsToday`) today's lessons
    /// haven't had their chance yet, so "Before you go" leaves them out.
    static func days(
        today: Date, includesToday: Bool = true, name: (UUID) -> String, context: NSManagedObjectContext
    ) -> [Day] {
        let start = AppCalendar.startOfDay(today)
        let calendar = AppCalendar.shared
        let plans = unanswered(today: today, context: context).filter { plan in
            includesToday || (plan.scheduledFor ?? start) < start
        }
        let ledger = UpNextLedger.synced.withRecords(in: context)
        let byDay = Dictionary(grouping: plans) { calendar.startOfDay(for: $0.scheduledFor ?? start) }
        return byDay.keys.sorted(by: >).map { day in
            let rows = (byDay[day] ?? []).map { plan in
                let children = plan.resolvedStudentIDs
                let absent = PresentationRecorder.absentStudentIDs(on: day, among: Set(children), context: context)
                return Row(
                    objectID: plan.objectID,
                    lessonName: plan.lesson?.name ?? plan.lessonTitleSnapshot ?? "A lesson",
                    day: day,
                    childNames: PresentationSessionSummary.list(children.map(name).sorted()),
                    absentNames: children.filter(absent.contains).map(name).sorted(),
                    asksFirst: asksFirst(plan, on: day, ledger: ledger)
                )
            }
            return Day(day: day, rows: rows)
        }
    }

    /// Math and Language always ask; any lesson asks when a child on it was
    /// marked not ready for it before.
    static func asksFirst(_ plan: CDLessonAssignment, on day: Date? = nil, ledger: UpNextLedger) -> Bool {
        // A child Danny skipped that day ("Not today") stays on his own plan;
        // the one tap would record her as given (bug hunt 2026-12-15).
        if let day {
            let skipped = Set(ledger.notToday(on: day).map { $0.uppercased() })
            if plan.resolvedStudentIDs.contains(where: { skipped.contains($0.uuidString.uppercased()) }) { return true }
        }
        if let area = plan.lesson?.area, let subject = UpNextSubject.subject(forArea: area),
           subject == .math || subject == .language {
            return true
        }
        let lessonID = plan.lessonID.uppercased()
        return plan.resolvedStudentIDs.contains { child in
            ledger.notReady(for: child.uuidString).keys.contains { $0.uppercased() == lessonID }
        }
    }

    /// Lessons given on `today` that made no work: the wrap-up offers Add work….
    static func givenWithoutWork(
        today: Date, name: (UUID) -> String, context: NSManagedObjectContext
    ) -> [Row] {
        let calendar = AppCalendar.shared
        let start = calendar.startOfDay(for: today)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(
            format: "presentedAt >= %@ AND presentedAt < %@", start as NSDate, end as NSDate
        )
        let given = context.safeFetch(request).filter { !$0.isDeleted && $0.isGiven }
        let ids = given.compactMap { $0.id?.uuidString }
        guard !ids.isEmpty else { return [] }
        let workRequest = CDFetchRequest(CDWorkModel.self)
        workRequest.predicate = NSPredicate(format: "presentationID IN %@", ids)
        let withWork = Set(context.safeFetch(workRequest).compactMap(\.presentationID))
        return given.filter { !withWork.contains($0.id?.uuidString ?? "") }.map { plan in
            Row(
                objectID: plan.objectID,
                lessonName: plan.lesson?.name ?? plan.lessonTitleSnapshot ?? "A lesson",
                day: start,
                childNames: PresentationSessionSummary.list(plan.resolvedStudentIDs.map(name).sorted()),
                absentNames: []
            )
        }
    }

    /// How many rows `days` holds.
    static func count(_ days: [Day]) -> Int { days.reduce(0) { $0 + $1.rows.count } }

    /// "Before you go: 3 lessons not answered", or "Before you go" with none.
    static func title(count: Int) -> String {
        guard count > 0 else { return "Before you go" }
        return "Before you go: \(UpNextWords.count(count, "lesson", "lessons")) not answered"
    }

    enum SweepError: LocalizedError {
        case gone, saveFailed

        var errorDescription: String? {
            switch self {
            case .gone: "This lesson is no longer planned. Nothing was changed."
            case .saveFailed: "Couldn't save the change. Try again."
            }
        }
    }

    /// "Given, all had it": recorded on its day for everyone there that day.
    @discardableResult
    static func givenAllHadIt(
        _ row: Row, context: NSManagedObjectContext, saveCoordinator: SaveCoordinator, now: Date = Date()
    ) throws -> LessonRecorder.Receipt {
        guard let plan = context.existing(CDLessonAssignment.self, row.objectID), !plan.isDeleted, !plan.isGiven else {
            throw SweepError.gone
        }
        return try LessonRecorder.give(
            plan, on: row.day, choices: LessonRecorder.Choices(),
            context: context, saveCoordinator: saveCoordinator, now: now
        ).receipt
    }

    /// "Back to Next up": the plan loses its date and waits, undated, with
    /// its children. Never closed or deleted. A plan of today's also marks
    /// its children sent back today, so a top-up later today doesn't put the
    /// lesson straight back on (`UpNextLedger.sentBack`).
    static func backToNextUp(
        _ row: Row, context: NSManagedObjectContext, saveCoordinator: SaveCoordinator,
        ledger: UpNextLedger = .synced, now: Date = Date()
    ) throws {
        guard let plan = context.existing(CDLessonAssignment.self, row.objectID), !plan.isDeleted, !plan.isGiven else {
            throw SweepError.gone
        }
        let transaction = ContextMutationTransaction(context: context)
        if let day = plan.scheduledFor, AppCalendar.shared.isDate(day, inSameDayAs: now) {
            ledger.withRecords(in: context).markSentBack(
                plan.resolvedStudentIDs.map(\.uuidString), on: AppCalendar.startOfDay(now)
            )
        }
        plan.unschedule()
        guard saveCoordinator.save(context, reason: "Sending a lesson back to Next up", alertOnFailure: false) else {
            transaction.rollback()
            throw SweepError.saveFailed
        }
        transaction.commit()
        PresentationDetailUtilities.notifyInboxRefresh()
    }

    /// The line after an answer.
    static func givenLine(_ row: Row, receipt: LessonRecorder.Receipt) -> String {
        "\(row.lessonName) recorded for \(UpNextWords.count(receipt.recorded.count, "child", "children"))."
    }

    static func backLine(_ row: Row) -> String {
        "\(row.lessonName) is back in Up next, with no day."
    }
}

/// Today's "Before you go" line: how many plans are unanswered, split by
/// earlier days and today.
struct TodaySweepCount: Equatable {
    var earlier = 0
    var today = 0

    /// The hour from which today's own lessons count toward the line (the
    /// 3:45 end-of-day chat comes after it).
    static let endOfDayHour = 15

    static func read(today: Date, context: NSManagedObjectContext) -> TodaySweepCount {
        let start = AppCalendar.startOfDay(today)
        var count = TodaySweepCount()
        for plan in LessonSweep.unanswered(today: today, context: context) {
            if let day = plan.scheduledFor, day >= start { count.today += 1 } else { count.earlier += 1 }
        }
        return count
    }

    /// How many the line names at `now`: earlier days' always, today's from
    /// `endOfDayHour`. Zero hides the line.
    func shown(at now: Date = Date()) -> Int {
        earlier + (Self.countsToday(at: now) ? today : 0)
    }

    /// Whether today's own lessons count as unanswered at `now`: only from
    /// `endOfDayHour`. Before then they are still to come, so neither the
    /// line nor "Before you go" names them (2026-12-17: the sheet listed
    /// three of the day's lessons at 8:29 in the morning).
    static func countsToday(at now: Date, calendar: Calendar = AppCalendar.shared) -> Bool {
        calendar.component(.hour, from: now) >= endOfDayHour
    }
}
