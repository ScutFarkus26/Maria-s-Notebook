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
        let people = candidates(in: context)
        if let picked, let lane = people.first(where: { $0.id?.uuidString == picked }) { return lane }
        return found(among: people, in: context)
    }

    /// The person lane teaching a block titled Kodesh, else one named Devora.
    static func found(among people: [CDTimetableLane], in context: NSManagedObjectContext) -> CDTimetableLane? {
        let request = CDFetchRequest(CDTimetableBlock.self)
        request.predicate = NSPredicate(format: "title CONTAINS[cd] %@ AND teacherLaneID != nil", "kodesh")
        let teachers = Set(context.safeFetch(request).compactMap { $0.teacherLaneID?.uppercased() })
        return people.first { lane in lane.id.map { teachers.contains($0.uuidString.uppercased()) } ?? false }
            ?? people.first { $0.name.range(of: "devora", options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}
