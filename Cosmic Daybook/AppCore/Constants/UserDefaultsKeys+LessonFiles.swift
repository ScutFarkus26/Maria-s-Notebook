import Foundation

// Keys for the weekly sweep of lesson files no record uses
// (`LessonFileOrphanSweep`), in a file of their own so parallel work on
// `UserDefaultsKeys.swift` doesn't collide. All device-only: none is synced,
// backed up or exported.

nonisolated extension UserDefaultsKeys {
    /// When the sweep last finished. It runs at most once every seven days.
    static var lessonFileSweepLastRun: String { CloudKitEnvironment.scoped("LessonFiles.orphanSweepLastRun") }

    /// The files first seen unreferenced, by path key, with when (seconds since
    /// the reference date), for the store named by `lessonFileSweepLedgerStore`.
    static var lessonFileSweepLedger: String { CloudKitEnvironment.scoped("LessonFiles.orphanSweepLedger") }

    /// The notebook store (`NSPersistentStore.identifier`) the ledger was kept
    /// for; a store rebuilt by Reset Local Cache starts a new one.
    static var lessonFileSweepLedgerStore: String { CloudKitEnvironment.scoped("LessonFiles.orphanSweepLedgerStore") }

    /// The last sweep's counts (`LessonFileOrphanSweep.Report`, JSON), which
    /// `data_checks` reports.
    static var lessonFileSweepReport: String { CloudKitEnvironment.scoped("LessonFiles.orphanSweepReport") }
}
