// CurriculumMapSettings.swift
// How long an area can go without a presentation before it is flagged, per
// area, because Art and Parsha have different rhythms than Math. The guide
// set it on the child's Three-Year View until the Learning tab replaced that
// view (2026-12-04); Claude's student_record still reads the stored choice.
// Stored in UserDefaults and carried by backups (BackupPreferencesService).

import Foundation

final class CurriculumMapSettings {
    static let defaultUntouchedDays = 90

    /// Days without a presentation before an area is flagged, unless overridden.
    let defaultUntouchedDays: Int

    /// Per-area overrides, keyed by the area's filing key.
    private let untouchedDaysByArea: [String: Int]

    init(defaults: UserDefaults = .standard) {
        let stored = defaults.integer(forKey: UserDefaultsKeys.curriculumMapUntouchedDays)
        defaultUntouchedDays = stored > 0 ? stored : Self.defaultUntouchedDays
        untouchedDaysByArea = defaults.dictionary(forKey: UserDefaultsKeys.curriculumMapUntouchedDaysByArea)
            as? [String: Int] ?? [:]
    }

    func untouchedDays(for area: String) -> Int {
        untouchedDaysByArea[ClassGridEngine.filingKey(area)] ?? defaultUntouchedDays
    }
}
