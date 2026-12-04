// RolloverService.swift
// Applies a school-year rollover: per-student outcomes (stay / promote / transfer /
// withdraw) written in one atomic save, with optional auto-logged observations.

import Foundation
import CoreData

// MARK: - Plan Types

/// Per-student outcome chosen in the school-year rollover flow.
enum RolloverOutcome: Hashable {
    case stay
    case promote(to: CDStudent.Level)
    case transfer
    case withdraw

    /// Short label for menus and summary lists.
    var label: String {
        switch self {
        case .stay: return "Stay"
        case .promote(let target): return "Promote to \(target.rawValue)"
        case .transfer: return "Transfer Out"
        case .withdraw: return "Withdraw"
        }
    }
}

/// The complete rollover to apply: one outcome per student (missing = stay),
/// a shared effective date, and whether to log an observation for each change.
struct RolloverPlan {
    var outcomes: [UUID: RolloverOutcome] = [:]
    var effectiveDate: Date = Date()
    var writeNotes: Bool = true
    /// What to do with each child's year-plan entries left over from the
    /// outgoing year (missing = leave them alone).
    var carryOver: [UUID: YearPlanCarryOverChoice] = [:]
    /// The day a re-dated run starts from. nil ⇒ the first open day of the
    /// incoming year, which is what the caller passes to `apply`.
    var carryOverLanding: Date?

    func outcome(for studentID: UUID?) -> RolloverOutcome {
        guard let studentID else { return .stay }
        return outcomes[studentID] ?? .stay
    }

    func carryOverChoice(for studentID: UUID?) -> YearPlanCarryOverChoice {
        guard let studentID else { return .leave }
        return carryOver[studentID] ?? .leave
    }
}

/// Counts shown in the review step and the applied confirmation.
struct RolloverSummary: Equatable {
    /// Keyed by the promotion *target* level.
    var promoted: [CDStudent.Level: Int] = [:]
    var transferred = 0
    var withdrawn = 0
    var staying = 0
    /// Lessons planned but not yet given that name a departing child; the
    /// rollover takes those children off them so the plans stop generating
    /// work for children who have left.
    var futurePlansForDeparting = 0
    /// Year-plan entries still pencilled in for departing children; the
    /// rollover marks these skipped so they stop accruing behind pace.
    var yearPlanEntriesForDeparting = 0
    /// Entries belonging to children who are staying or being promoted whose
    /// targets fell in the outgoing year (last year's intentions): how many
    /// the plan re-dates, and how many it skips.
    var carriedOverToRedate = 0
    var carriedOverToSkip = 0
    /// How many children each choice touches — the review states the two
    /// actions separately.
    var carriedOverRedateChildren = 0
    var carriedOverSkipChildren = 0

    var changeCount: Int { promoted.values.reduce(0, +) + transferred + withdrawn }

    /// "2 promoted to Upper · 7 promoted to Adolescent · 12 transferred · 1 withdrawn · 11 stay"
    var text: String {
        var parts: [String] = []
        for level in CDStudent.Level.allCases {
            if let count = promoted[level], count > 0 {
                parts.append("\(count) promoted to \(level.shortTitle)")
            }
        }
        if transferred > 0 { parts.append("\(transferred) transferred") }
        if withdrawn > 0 { parts.append("\(withdrawn) withdrawn") }
        parts.append("\(staying) stay")
        return parts.joined(separator: " · ")
    }

    /// Counts the carried-over entries belonging to children who are staying or
    /// being promoted, split by the choice made for each. Departing children
    /// are excluded on purpose: their whole plan is skipped by the departure
    /// cascade, and counting it here twice would make the review lie.
    fileprivate mutating func addCarryOverCounts(
        for plan: RolloverPlan, students: [CDStudent], context: NSManagedObjectContext, yearStart: Date
    ) {
        for studentID in RolloverService.continuingStudentIDs(in: plan, students: students) {
            let choice = plan.carryOverChoice(for: studentID)
            guard choice != .leave else { continue }
            let count = YearPlanCarryOver.entries(for: studentID, in: context, yearStart: yearStart).count
            guard count > 0 else { continue }
            switch choice {
            case .leave:
                continue
            case .redate:
                carriedOverToRedate += count
                carriedOverRedateChildren += 1
            case .skip:
                carriedOverToSkip += count
                carriedOverSkipChildren += 1
            }
        }
    }
}

// MARK: - Service

enum RolloverService {

    /// Pure summary of what a plan would do to the given roster. Pass a
    /// context to also count the planned lessons departing children are on.
    /// `carryOverBefore` is the first day of the year being rolled into
    /// (`carriedOverBefore`).
    static func summary(
        for plan: RolloverPlan, students: [CDStudent], context: NSManagedObjectContext? = nil,
        carryOverBefore: Date? = nil
    ) -> RolloverSummary {
        var result = RolloverSummary()
        for student in students {
            switch plan.outcome(for: student.id) {
            case .stay:
                result.staying += 1
            case .promote(let target):
                result.promoted[target, default: 0] += 1
            case .transfer:
                result.transferred += 1
            case .withdraw:
                result.withdrawn += 1
            }
        }
        if let context {
            let departing = departingStudentIDs(in: plan, students: students)
            result.futurePlansForDeparting = StudentDeparturePlans
                .futurePlans(for: departing, in: context)
                .count
            result.yearPlanEntriesForDeparting = StudentDeparturePlans
                .plannedEntries(for: departing, in: context)
                .count
            result.addCarryOverCounts(
                for: plan, students: students, context: context,
                yearStart: carriedOverBefore(carryOverBefore)
            )
        }
        return result
    }

    /// Children staying or being promoted — the only ones a carry-over choice
    /// applies to. A departing child's whole plan is skipped by the departure
    /// cascade, and that decision wins.
    static func continuingStudentIDs(in plan: RolloverPlan, students: [CDStudent]) -> [UUID] {
        students.compactMap { student in
            switch plan.outcome(for: student.id) {
            case .stay, .promote: return student.id
            case .transfer, .withdraw: return nil
            }
        }
    }

    static func departingStudentIDs(in plan: RolloverPlan, students: [CDStudent]) -> [UUID] {
        students.compactMap { student in
            switch plan.outcome(for: student.id) {
            case .transfer, .withdraw: return student.id
            case .stay, .promote: return nil
            }
        }
    }

    enum ApplyError: LocalizedError {
        case saveFailed

        var errorDescription: String? {
            "Couldn't save the move to the new school year, so nothing was changed. Try again."
        }
    }

    /// Applies the plan in a single context save (atomic: everything lands or nothing does).
    /// Returns the number of students changed. A failed save rolls every change
    /// back and throws, so the sheet never reports a rollover that didn't land.
    @discardableResult
    static func apply(
        _ plan: RolloverPlan,
        students: [CDStudent],
        incomingYearLabel: String,
        carryOverLanding: Date? = nil,
        carryOverBefore: Date? = nil,
        context: NSManagedObjectContext,
        ledger: DepartureSkipLedger = .synced
    ) throws -> Int {
        var changed = 0
        let repository = StudentRepository(context: context)
        for student in students {
            let outcome = plan.outcome(for: student.id)
            // The note describes the move, so build it before mutating the level.
            let noteBody = noteBody(for: outcome, student: student, incomingYearLabel: incomingYearLabel)

            switch outcome {
            case .stay:
                continue
            case .promote(let target):
                guard target != student.level else { continue }
                StudentLevelHistory.change(student, to: target, on: plan.effectiveDate)
            case .transfer, .withdraw:
                // The student page's departure (status and last day together,
                // her groups, her open work once the day has passed, the
                // un-skip list), plus the rollover's own choice: her whole
                // plan comes off now, not only what lies after her last day.
                repository.updateEnrollment(
                    student, status: outcome == .transfer ? .transferred : .withdrawn,
                    lastDay: plan.effectiveDate, ledger: ledger
                )
                retractFuturePlans(for: student, context: context, ledger: ledger)
            }
            student.modifiedAt = Date()
            changed += 1

            if plan.writeNotes, let noteBody, let studentID = student.id {
                makeNote(body: noteBody, studentID: studentID, date: plan.effectiveDate, context: context)
            }
        }
        // After the student loop, so a departing child's entries are already
        // skipped by the departure cascade and are never re-dated first.
        let carried = applyCarryOver(
            plan, students: students,
            landing: carryOverLanding ?? plan.carryOverLanding ?? Date(),
            yearStart: carriedOverBefore(carryOverBefore),
            context: context
        )
        if changed > 0 || carried > 0 {
            guard context.safeSave() else {
                context.rollback()
                throw ApplyError.saveFailed
            }
        }
        return changed
    }

    /// Entries targeted before this are the outgoing year's, which the
    /// rollover carries over: the incoming year's first day, as the caller
    /// passes it. Without one, the current school year's start, which is
    /// right only once the new year has begun: a rollover done in June (the
    /// usual time) counted only the year before last and left the year
    /// being closed out untouched.
    static func carriedOverBefore(_ incomingYearStart: Date?) -> Date {
        incomingYearStart ?? YearPlanStaleness.currentYearStart()
    }

    /// Applies each continuing child's carry-over choice. Returns how many
    /// entries were moved or skipped. Does not save.
    @discardableResult
    private static func applyCarryOver(
        _ plan: RolloverPlan,
        students: [CDStudent],
        landing: Date,
        yearStart: Date,
        context: NSManagedObjectContext
    ) -> Int {
        var touched = 0
        for studentID in continuingStudentIDs(in: plan, students: students) {
            let choice = plan.carryOverChoice(for: studentID)
            guard choice != .leave else { continue }
            let entries = YearPlanCarryOver.entries(for: studentID, in: context, yearStart: yearStart)
            guard !entries.isEmpty else { continue }
            switch choice {
            case .leave:
                continue
            case .redate:
                touched += YearPlanCarryOver.redate(entries, landingOn: landing, in: context)
            case .skip:
                touched += YearPlanCarryOver.skip(entries)
            }
        }
        return touched
    }

    /// A child who has left should not be on lessons still to be given —
    /// those plans generate work naming her when they are presented — nor
    /// should her year plan keep pencilling in lessons she will not be here
    /// for. The entries are skipped, not deleted, so a return finds them.
    private static func retractFuturePlans(
        for student: CDStudent, context: NSManagedObjectContext, ledger: DepartureSkipLedger
    ) {
        guard let studentID = student.id else { return }
        // Through the departure's own retract, so re-enrolling her un-skips
        // these entries (`StudentDeparture.returning`).
        StudentDeparture.retract(
            studentID: studentID,
            plans: StudentDeparturePlans.futurePlans(for: studentID, in: context),
            entries: StudentDeparturePlans.plannedEntries(for: studentID, in: context),
            in: context, ledger: ledger
        )
    }

    // MARK: - Notes

    private static func noteBody(
        for outcome: RolloverOutcome,
        student: CDStudent,
        incomingYearLabel: String
    ) -> String? {
        switch outcome {
        case .stay:
            return nil
        case .promote(let target):
            guard target != student.level else { return nil }
            return "Promoted from \(student.level.shortTitle) to \(target.shortTitle) "
                + "for the \(incomingYearLabel) school year."
        case .transfer:
            return "Transferred to another class at the end of the school year "
                + "(before \(incomingYearLabel))."
        case .withdraw:
            return "Withdrawn at the end of the school year (before \(incomingYearLabel))."
        }
    }

    /// Mirrors the presentation-outcome note path: a student-scoped observation,
    /// flagged for reports so departing students always have report content.
    private static func makeNote(
        body: String,
        studentID: UUID,
        date: Date,
        context: NSManagedObjectContext
    ) {
        let note = CDNote(context: context)
        note.body = body
        note.scope = .student(studentID)
        // Date the note at the transition itself so it lands in the outgoing year's timeline.
        note.createdAt = date
        note.updatedAt = date
        note.includeInReport = true
        // Written by the app, not the guide: it isn't an observation of her
        // (no "last observed"; domain logic review A11).
        note.reportedBy = CDNote.appReporter
        note.syncStudentLinks(in: context)
    }
}
