//
//  UpNextLedger+SampleClass.swift
//  Cosmic Daybook
//
//  Up next in the Sample Class (plan "Today follow-ups", Danny 2026-12-06:
//  "why not... put it on"). The Sample Class keeps a ledger of its own: the
//  key-value half in a local defaults suite, never iCloud, and the record
//  half (Up next's marks, the strand picks) in the Sample Class's own store,
//  a local file that never syncs. Nothing it marks reaches My Class.
//
//  `withRecords(in:)` and `withPickRecords(in:)` are the one way every reader
//  and writer reaches the ledger with a context. Given a Sample Class
//  context they swap to this ledger, whatever the ledger was made as, so a
//  path that still says `.synced` can't reach My Class's marks from there.
//

import CoreData
import Foundation

extension UpNextLedger {

    /// The local defaults suite the Sample Class's key-value marks live in.
    nonisolated static let sampleClassSuiteName = "CosmicDaybook.SampleClass.UpNext"

    /// The Sample Class's own ledger.
    static var sampleClass: UpNextLedger {
        let defaults = UserDefaults(suiteName: sampleClassSuiteName) ?? .standard
        var ledger = UpNextLedger(
            read: { key in defaults.stringArray(forKey: key) ?? [] },
            write: { key, value in
                if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        )
        ledger.isSampleClass = true
        return ledger
    }

    /// Whether `context` works in the Sample Class's store.
    static func isSampleClass(_ context: NSManagedObjectContext) -> Bool {
        context.persistentStoreCoordinator?.name == CoreDataStack.sampleClassroomCoordinatorName
    }

    /// This ledger, or the Sample Class's when `context` belongs to it.
    func forClass(of context: NSManagedObjectContext) -> UpNextLedger {
        Self.isSampleClass(context) && !isSampleClass ? Self.sampleClass : self
    }
}
