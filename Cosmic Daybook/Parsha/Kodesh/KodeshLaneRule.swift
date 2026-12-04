// KodeshLaneRule.swift
// Which Schedules lane is the Kodesh teacher's, and whether it leaves the
// day (plan "Jewish school add-on", Kodesh schedule), as plain values so
// the notebook (`KodeshTeacher`) and the Daybook Assistant's Schedule tab
// share one rule. The Assistant compiles this file.

import Foundation

nonisolated enum KodeshLaneRule {

    /// Her lane among `lanes`: the picked one when it's there, else the
    /// person teaching blocks called Kodesh (`kodeshTeacherIDs`, upper-cased
    /// lane ids), else a person named Devora. Never the guide or a room.
    static func lane(
        among lanes: [TimetableLaneSnapshot], picked: String?, kodeshTeacherIDs: Set<String>
    ) -> TimetableLaneSnapshot? {
        let people = lanes.filter { $0.kind == .person && !$0.isGuide }
        if let picked, let lane = people.first(where: { $0.id.uuidString == picked }) { return lane }
        return people.first { kodeshTeacherIDs.contains($0.id.uuidString.uppercased()) }
            ?? people.first { $0.name.range(of: "devora", options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// The lane to leave off the Schedule tab, read from iCloud key-value
    /// settings: hers while the add-on's Kodesh part is off, else none. On
    /// an assistant's own iCloud nothing is stored, so nothing is hidden.
    static func hiddenLaneIDs(
        among lanes: [TimetableLaneSnapshot], kodeshTeacherIDs: Set<String>,
        store: NSUbiquitousKeyValueStore = .default
    ) -> Set<UUID> {
        hiddenLaneIDs(
            among: lanes, kodeshTeacherIDs: kodeshTeacherIDs,
            stored: { store.object(forKey: $0) as? Bool },
            picked: store.string(forKey: JudaicAddOnFlags.keyPrefix + "kodeshLaneID")
        )
    }

    /// The same, from the stored switches and the picked lane id.
    static func hiddenLaneIDs(
        among lanes: [TimetableLaneSnapshot], kodeshTeacherIDs: Set<String>,
        stored: (String) -> Bool?, picked: String?
    ) -> Set<UUID> {
        guard !JudaicAddOnFlags.resolve(stored: stored, hasHebrewData: true).kodesh else { return [] }
        return lane(among: lanes, picked: picked, kodeshTeacherIDs: kodeshTeacherIDs).map { [$0.id] } ?? []
    }
}
