import Foundation
import Testing
@testable import CosmicDaybook

/// Plan "Up next rules in Settings": with every new setting at its standard
/// value, the planner gives exactly what it gave before the settings existed,
/// on 300 seeded classes (`UpNextParityScenarios`).
struct UpNextParityTests {
    @Test func standardSettingsPlanExactlyAsBefore() {
        let now = UpNextParityScenarios.fingerprints()
        #expect(now.count == UpNextParityGolden.fingerprints.count)
        let changed = zip(now, UpNextParityGolden.fingerprints).enumerated().filter { $0.element.0 != $0.element.1 }
        #expect(changed.isEmpty, "Seeds that plan differently: \(changed.map(\.offset).prefix(20))")
    }

    /// Settings decoded from before these settings existed read the standard values.
    @Test func oldSavedSettingsDecodeToStandard() throws {
        let old = #"{"largestGroup":5,"waitForGroupDays":2,"postpones":2,"notReadyFlag":2,"modes":[]}"#
        let decoded = try JSONDecoder().decode(UpNextSettings.self, from: Data(old.utf8))
        #expect(decoded == UpNextSettings.standard)
    }
}
