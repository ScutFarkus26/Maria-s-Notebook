// ParshaLinkActivity.swift
// What the record says about linked lessons, week by week (plan "Jewish
// school add-on", steps 5 and 6): given that week, planned for a day of it,
// in the Inbox, or not planned. Read once for a set of lessons (one fetch of
// their plans, one of their records), then asked about any week.

import CoreData
import Foundation

/// Where one linked lesson stands in one week.
nonisolated enum LinkStanding: Equatable, Sendable {
    /// Given on `day`, to `children` children.
    case given(day: Date, children: Int)
    /// Planned for `day` (nil: in the Inbox, no day yet) for `children` children.
    case planned(day: Date?, children: Int)
    case notPlanned

    /// The word the map and the sheet print beside the color.
    var label: String {
        switch self {
        case .given: return "Given"
        case .planned: return "Planned"
        case .notPlanned: return "Not planned"
        }
    }
}

struct ParshaLinkActivity {
    private struct Dated {
        let day: Date
        let children: Int
    }

    private var given: [String: [Dated]] = [:]
    private var planned: [String: [Dated]] = [:]
    private var inbox: [String: Int] = [:]

    /// Reads the plans and records of the lessons `lessonIDs` names.
    init(lessonIDs: Set<String>, in context: NSManagedObjectContext,
         calendar: Calendar = HebrewParshaService.gregorian) {
        guard !lessonIDs.isEmpty else { return }
        let ids = Array(lessonIDs)
        let plans = CDFetchRequest(CDLessonAssignment.self)
        plans.predicate = NSPredicate(format: "lessonID IN %@", ids)
        for plan in context.safeFetch(plans) where !plan.isDeleted {
            let children = plan.studentIDs.count
            if plan.isPresented, let day = plan.presentedAt {
                given[plan.lessonID, default: []].append(Dated(day: calendar.startOfDay(for: day), children: children))
            } else if !plan.isPresented {
                if let day = plan.scheduledForDay ?? plan.scheduledFor {
                    planned[plan.lessonID, default: []].append(
                        Dated(day: calendar.startOfDay(for: day), children: children)
                    )
                } else {
                    inbox[plan.lessonID, default: 0] += children
                }
            }
        }
        // Records given another way (marked presented, a meeting) count too,
        // a child once a day.
        let records = CDFetchRequest(CDLessonPresentation.self)
        records.predicate = NSPredicate(format: "lessonID IN %@ AND presentedAt != nil", ids)
        var byLessonDay: [String: [Date: Set<String>]] = [:]
        for record in context.safeFetch(records) where !record.isDeleted {
            guard let day = record.presentedAt.map(calendar.startOfDay) else { continue }
            byLessonDay[record.lessonID, default: [:]][day, default: []].insert(record.studentID)
        }
        for (lessonID, days) in byLessonDay {
            for (day, children) in days where !(given[lessonID] ?? []).contains(where: { $0.day == day }) {
                given[lessonID, default: []].append(Dated(day: day, children: children.count))
            }
        }
    }

    /// Where `lessonID` stands in `week`. `countsInbox`: an Inbox plan counts
    /// as planned (the coming week, where it can still go on a day).
    func standing(of lessonID: String, in week: JewishWeek, countsInbox: Bool = false) -> LinkStanding {
        if let hit = (given[lessonID] ?? []).filter({ week.contains($0.day) }).max(by: { $0.day < $1.day }) {
            return .given(day: hit.day, children: hit.children)
        }
        if let hit = (planned[lessonID] ?? []).filter({ week.contains($0.day) }).min(by: { $0.day < $1.day }) {
            return .planned(day: hit.day, children: hit.children)
        }
        if countsInbox, let children = inbox[lessonID], children > 0 {
            return .planned(day: nil, children: children)
        }
        return .notPlanned
    }

    /// The last day `lessonID` was given before `date`, if ever.
    func lastGiven(_ lessonID: String, before date: Date) -> Date? {
        (given[lessonID] ?? []).map(\.day).filter { $0 < date }.max()
    }
}
