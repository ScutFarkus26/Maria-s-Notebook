// WorkModelEntity+NeededFirst.swift
// "Needed first" on a piece of practice or follow-up (plan "Giving a
// lesson", step 4): she should finish it before her next lesson in the
// strand. Kept in `scheduledReasonRaw`, a string no other code reads, so no
// schema change; it syncs, is backed up and is undone with the row. An older
// build ignores it.

import CoreData
import Foundation

nonisolated extension CDWorkModel {
    static let neededFirstReason = "neededFirst"

    /// Whether this work must be done before her next lesson in the strand.
    var isNeededFirst: Bool {
        get { scheduledReasonRaw == Self.neededFirstReason }
        set {
            if newValue {
                scheduledReasonRaw = Self.neededFirstReason
            } else if scheduledReasonRaw == Self.neededFirstReason {
                scheduledReasonRaw = nil
            }
        }
    }
}
