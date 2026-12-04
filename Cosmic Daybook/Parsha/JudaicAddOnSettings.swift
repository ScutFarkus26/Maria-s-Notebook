// JudaicAddOnSettings.swift
// The Jewish school add-on's switches as the notebook reads and writes them
// (plan "Jewish school add-on", step 1): iCloud key-value settings through
// `SyncedPreferencesStore`, so the Mac and the iPad agree, and the open
// notebook's Hebrew data for a switch never set. Views read the result from
// the environment (`\.judaicAddOn`), set once for the whole scene.

import CoreData
import SwiftUI

@MainActor
@Observable
final class JudaicAddOnSettings {
    static let shared = JudaicAddOnSettings()

    @ObservationIgnored private let store = SyncedPreferencesStore.shared
    /// Whether My Class has Hebrew data, read from its store; nil until read.
    private(set) var hasHebrewData: Bool?
    @ObservationIgnored private var lastCheck: Date?

    private init() {
        // The retired in-app parsha suggestions' cache (2026-12-04): nothing reads it now.
        UserDefaults.standard.removeObject(forKey: "ParshaSuggestionCache.v1")
    }

    /// What shows. Reading it registers the caller with Observation, so a
    /// switch flipped here or on another device redraws it.
    var flags: JudaicAddOnFlags {
        _ = store.changeCount
        return JudaicAddOnFlags.resolve(
            stored: { [store] in store.get(key: $0) as? Bool }, hasHebrewData: hasHebrewData ?? true
        )
    }

    /// Reads whether My Class has Hebrew data, at most once a minute unless
    /// `force`d. Its own notebook, never the Sample Class, whose made-up
    /// children and links would turn the add-on on for a fresh install.
    func refreshHebrewData(in myClass: NSManagedObjectContext, force: Bool = false) {
        if !force, hasHebrewData == true { return }
        if !force, let lastCheck, Date().timeIntervalSince(lastCheck) < 60 { return }
        lastCheck = Date()
        let found = ParshaConnectionService.notebookHasHebrewData(in: myClass)
        if hasHebrewData != found { hasHebrewData = found }
    }

    // MARK: - Switches

    /// The main switch as it stands (stored, or the notebook's default).
    var isEnabled: Bool { flags.isEnabled }

    func setEnabled(_ isOn: Bool) {
        store.set(isOn, forKey: JudaicAddOnFlags.enabledKey)
    }

    /// A part's own switch, apart from the main one.
    func isPartOn(_ part: JudaicAddOnFlags.Part) -> Bool {
        _ = store.changeCount
        return (store.get(key: part.key) as? Bool) ?? true
    }

    func setPart(_ part: JudaicAddOnFlags.Part, isOn: Bool) {
        store.set(isOn, forKey: part.key)
    }

    // MARK: - Kodesh teacher

    /// The Schedules person lane Danny picked as the Kodesh teacher, by id;
    /// nil for none picked (`KodeshTeacher` then finds her).
    var kodeshLaneID: String? {
        _ = store.changeCount
        return (store.get(key: KodeshTeacher.laneKey) as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    func setKodeshLaneID(_ id: String?) {
        store.set(id ?? "", forKey: KodeshTeacher.laneKey)
    }

    /// The lanes the Schedules page hides: hers, while the Kodesh part is off.
    func hiddenScheduleLaneIDs(in context: NSManagedObjectContext) -> Set<UUID> {
        guard !flags.kodesh, let id = KodeshTeacher.lane(picked: kodeshLaneID, in: context)?.id else { return [] }
        return [id]
    }
}

extension EnvironmentValues {
    /// Which parts of the Jewish school add-on show. Set for the scene by
    /// `activeClassroomEnvironment`; everything on where nothing set it.
    @Entry var judaicAddOn: JudaicAddOnFlags = .allOn
}
