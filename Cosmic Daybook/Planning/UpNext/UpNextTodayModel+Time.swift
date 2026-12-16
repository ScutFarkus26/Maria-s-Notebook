//
//  UpNextTodayModel+Time.swift
//  Cosmic Daybook
//
//  Time is the day's only limit (Danny, 2026-12-11: "remove the limit. time
//  should be the only limit."). The engine no longer stops at a number of
//  lessons; the running list's timing rule (`UpNextTiming`) decides what fits
//  between the day's start and clean-up, stepping around blocks. The morning
//  write adds only today's picks that fit, and the day check counts the
//  lessons on today's calendar that don't.
//

import CoreData
import Foundation

extension UpNextTodayModel {

    /// The token a pick has on the running list before it is written.
    static func token(_ pick: UpNextPick) -> String {
        UpNextToken(planID: pick.planID, lessonID: pick.lessonID, children: pick.children).text
    }

    /// Today's unwritten picks that the running list places on today.
    func fittingToday(_ list: UpNextRunningList) -> Set<String> {
        Set(list.rows.filter { $0.timed.dayIndex == 0 && $0.planID == nil }.map(\.token.text))
    }

    /// "No time today for Ora and Lucy; they go first Monday.": children Up
    /// next picked a lesson for today who have none that fits today. Empty
    /// when everyone has one.
    func missingOutLine(_ result: UpNextResult, loaded: UpNextLoader.Loaded, list: UpNextRunningList) -> String {
        let picked = Set(result.today.picks.filter { !$0.isGiven }.flatMap(\.children))
        guard !picked.isEmpty else { return "" }
        let placed = Set(list.rows.filter { $0.timed.dayIndex == 0 }.flatMap(\.children))
        let out = picked.filter { !placed.contains($0.uppercased()) }.compactMap { names[$0] }.sorted()
        guard !out.isEmpty else { return "" }
        let when = loaded.input.upcomingSchoolDays.first.map { UpNextWords.weekday($0) } ?? "next time"
        return "No time today for \(PresentationSessionSummary.list(out)); "
            + "\(out.count == 1 ? "she goes" : "they go") first \(when)."
    }

    /// Lessons on today's calendar, not given, that don't fit before clean-up.
    func countNotFitting(_ result: UpNextResult, list: UpNextRunningList) -> Int {
        let planned = Set(result.today.picks.filter { $0.planID != nil && !$0.isGiven }.map(Self.token))
        guard !planned.isEmpty else { return 0 }
        return list.rows.filter { row in
            guard planned.contains(row.token.text), !row.isGiven, row.timed.dayIndex != 0 else { return false }
            // The first one past clean-up says so; the ones after it follow it
            // without a reason. A child absent, away or moved at Start is not time.
            switch row.timed.skipped[0] ?? row.timed.why {
            case .some(.absent), .some(.awayRestOfDay), .some(.moved), .some(.twiceInHalf),
                 .some(.specialCase): return false
            default: return true
            }
        }.count
    }

    /// Books the children due for a meeting before today's picks are
    /// written, so an overdue child's held time is in the list the picks are
    /// fitted to. Never after clean-up: a Mac opened at 8 PM booked today's
    /// due children for today.
    func bookDueMeetings(now: Date, ledger: UpNextLedger, context: NSManagedObjectContext) {
        let first = UpNextTimingDays.days(from: now, count: 1, ledger: ledger, in: context, calendar: calendar).first
        guard !Self.isPastCleanUp(first, now: now, calendar: calendar) else { return }
        UpNextMeetingBooking.bookDue(today: now, absent: first?.absent ?? [], in: context)
    }

    /// Whether `now` is on `day` and at or after its clean-up.
    static func isPastCleanUp(_ day: UpNextTimingDay?, now: Date, calendar: Calendar) -> Bool {
        guard let day, calendar.isDate(day.day, inSameDayAs: now) else { return false }
        return calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now) >= day.cleanUp
    }

    /// The running list for a result; a refresh builds it once and hands it
    /// to the three helpers above.
    func runningList(
        _ result: UpNextResult, loaded: UpNextLoader.Loaded, context: NSManagedObjectContext, now: Date
    ) -> UpNextRunningList {
        UpNextRunningListBuilder.build(
            reading: (result, loaded), ledger: ledger, context: context, now: now, calendar: calendar
        )
    }
}
