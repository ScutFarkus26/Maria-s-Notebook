// KodeshTeacher.swift
// Which Schedules person lane is the Kodesh (Judaic) teacher (plan "Jewish
// school add-on", Kodesh schedule): the one Danny picked in Settings ›
// Add-ons, kept in the add-on's iCloud key-value settings by lane id, or,
// with none picked (or a pick this notebook doesn't have, as in the Sample
// Class), the person lane that teaches the blocks called Kodesh, else one
// named Morah Devora. Her lanes and blocks stay ordinary Schedules data;
// the add-on only decides where she shows.

import CoreData
import Foundation

enum KodeshTeacher {

    /// The picked lane's id, as a string.
    static let laneKey = JudaicAddOnFlags.keyPrefix + "kodeshLaneID"

    /// Person lanes that could be her: every person but the guide, in lane order.
    static func candidates(in context: NSManagedObjectContext) -> [CDTimetableLane] {
        TimetableService.lanes(in: context).filter { $0.kind == .person && !$0.isGuide && $0.id != nil }
    }

    /// Her lane: the picked one when this notebook has it, else the one found.
    static func lane(picked: String?, in context: NSManagedObjectContext) -> CDTimetableLane? {
        pick(picked, among: candidates(in: context), in: context)
    }

    /// The person lane teaching a block titled Kodesh, else one named Devora.
    static func found(among people: [CDTimetableLane], in context: NSManagedObjectContext) -> CDTimetableLane? {
        pick(nil, among: people, in: context)
    }

    /// The upper-cased lane ids of whoever teaches a block titled Kodesh.
    static func kodeshTeacherIDs(in context: NSManagedObjectContext) -> Set<String> {
        let request = CDFetchRequest(CDTimetableBlock.self)
        request.predicate = NSPredicate(format: "title CONTAINS[cd] %@ AND teacherLaneID != nil", "kodesh")
        return Set(context.safeFetch(request).compactMap { $0.teacherLaneID?.uppercased() })
    }

    private static func pick(
        _ picked: String?, among people: [CDTimetableLane], in context: NSManagedObjectContext
    ) -> CDTimetableLane? {
        let snapshots = people.compactMap(TimetableLaneSnapshot.init)
        guard let lane = KodeshLaneRule.lane(
            among: snapshots, picked: picked, kodeshTeacherIDs: kodeshTeacherIDs(in: context)
        ) else { return nil }
        return people.first { $0.id == lane.id }
    }
}
