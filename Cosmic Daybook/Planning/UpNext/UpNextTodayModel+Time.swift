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
    func fittingToday(
        _ result: UpNextResult, loaded: UpNextLoader.Loaded, context: NSManagedObjectContext, now: Date
    ) -> Set<String> {
        let list = runningList(result, loaded: loaded, context: context, now: now)
        return Set(list.rows.filter { $0.timed.dayIndex == 0 && $0.planID == nil }.map(\.token.text))
    }

    /// "No time today for Ora and Lucy; they go first Monday.": children Up
    /// next picked a lesson for today who have none that fits today. Empty
    /// when everyone has one.
    func missingOutLine(
        _ result: UpNextResult, loaded: UpNextLoader.Loaded, context: NSManagedObjectContext, now: Date
    ) -> String {
        let picked = Set(result.today.picks.filter { !$0.isGiven && !$0.isWholeClass }.flatMap(\.children))
        guard !picked.isEmpty else { return "" }
        let list = runningList(result, loaded: loaded, context: context, now: now)
        let placed = Set(list.rows.filter { $0.timed.dayIndex == 0 }.flatMap(\.children))
        let out = picked.filter { !placed.contains($0.uppercased()) }.compactMap { names[$0] }.sorted()
        guard !out.isEmpty else { return "" }
        let when = loaded.input.upcomingSchoolDays.first.map { UpNextWords.weekday($0) } ?? "next time"
        return "No time today for \(PresentationSessionSummary.list(out)); "
            + "\(out.count == 1 ? "she goes" : "they go") first \(when)."
    }

    /// Lessons on today's calendar, not given, that don't fit before clean-up.
    func countNotFitting(
        _ result: UpNextResult, loaded: UpNextLoader.Loaded, context: NSManagedObjectContext, now: Date
    ) -> Int {
        let planned = Set(result.today.picks.filter { $0.planID != nil && !$0.isGiven }.map(Self.token))
        guard !planned.isEmpty else { return 0 }
        let list = runningList(result, loaded: loaded, context: context, now: now)
        return list.rows.filter { row in
            guard planned.contains(row.token.text), !row.isGiven, row.timed.dayIndex != 0 else { return false }
            // The first one past clean-up says so; the ones after it follow it
            // without a reason. A child absent, away or moved at Start is not time.
            switch row.timed.skipped[0] ?? row.timed.why {
            case .some(.absent), .some(.awayRestOfDay), .some(.moved), .some(.twiceInHalf): return false
            default: return true
            }
        }.count
    }

    private func runningList(
        _ result: UpNextResult, loaded: UpNextLoader.Loaded, context: NSManagedObjectContext, now: Date
    ) -> UpNextRunningList {
        UpNextRunningListBuilder.build(
            reading: (result, loaded), ledger: ledger, context: context, now: now, calendar: calendar
        )
    }
}
