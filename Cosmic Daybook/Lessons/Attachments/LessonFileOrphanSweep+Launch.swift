//
//  LessonFileOrphanSweep+Launch.swift
//  Cosmic Daybook
//
//  When the sweep of lesson files no record uses runs, and what it keeps
//  between runs.
//

import CoreData
import Foundation
import OSLog

nonisolated extension LessonFileOrphanSweep {

    // MARK: - The launch's one call

    /// Sweeps the Lesson Files folder when it's due: at most once every seven
    /// days, on the Mac only, in the copy of the app that has the store files
    /// to itself, on the real notebook in Production (never a temporary
    /// store, a Development build's store or a test run's), and not while a
    /// first download from iCloud is under way. One sweep is enough: the
    /// folder is the same on every device, and the Mac's copy is the one
    /// Claude attaches through and `data_checks` reads. Logs what it found and
    /// moved, and keeps the counts for `data_checks`.
    @MainActor
    static func runIfDue(coreDataStack: CoreDataStack, defaults: UserDefaults = .standard) async {
        #if os(macOS)
        let now = Date()
        guard CoreDataStack.isPrimaryProcess,
              !DatabaseInitializationService.isInMemorySession(defaults: defaults),
              CloudKitEnvironment.current == .production,
              ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
              !FirstDownloadGate.isArmed(defaults: defaults),
              isDue(lastRun: defaults.object(forKey: UserDefaultsKeys.lessonFileSweepLastRun) as? Date, now: now),
              let store = coreDataStack.privatePersistentStore?.identifier else { return }
        let syncOn = CoreDataStack.syncPreferred(in: defaults)
        let lastImport = AppBootstrapper.caughtUpWithoutImports(syncPreferred: syncOn)
            ?? ImportWatermark.lastImport(into: .notebook, of: coreDataStack, defaults: defaults)
        let references = liveReferences(coreDataStack.newBackgroundContext())
        do {
            let (report, ledger) = try await sweep(
                storage: LessonFileStorage.storage, ledger: loadLedger(from: defaults).forStore(store),
                lastImport: lastImport, now: now, references: references
            )
            saveLedger(ledger, to: defaults)
            if let data = try? JSONEncoder().encode(report) {
                defaults.set(data, forKey: UserDefaultsKeys.lessonFileSweepReport)
            }
            defaults.set(now, forKey: UserDefaultsKeys.lessonFileSweepLastRun)
            log(report, waiting: ledger.firstSeen.count)
        } catch Stop.noICloud {
            logger.notice("Lesson files sweep skipped: iCloud Drive isn't available")
        } catch {
            logger.warning("Lesson files sweep stopped, nothing moved: \(String(describing: error), privacy: .public)")
        }
        #endif
    }

    /// What the notebook's records point at, read on `background`, and the
    /// Sample Class's while it shows (its lessons use the notebook's files).
    private static func liveReferences(
        _ background: NSManagedObjectContext
    ) -> @Sendable () async throws -> Set<String> {
        let folder = LessonFileStorage.storage.folderName
        return {
            var keys = try await background.perform { try referencedKeys(in: background, folderName: folder) }
            if let sample = await MainActor.run(body: { LessonFileStorage.showingSampleClass }) {
                keys.formUnion(try await sample.perform { try referencedKeys(in: sample, folderName: folder) })
            }
            return keys
        }
    }

    /// Due when it never ran, or last ran `grace` or more ago (or at a time
    /// still to come, left by a clock that ran ahead).
    static func isDue(lastRun: Date?, now: Date) -> Bool {
        guard let lastRun, lastRun <= now else { return true }
        return now.timeIntervalSince(lastRun) >= grace
    }

    // MARK: - Kept between runs

    /// The last sweep's counts, nil before the first.
    static func lastReport(in defaults: UserDefaults = .standard) -> Report? {
        guard let data = defaults.data(forKey: UserDefaultsKeys.lessonFileSweepReport) else { return nil }
        return try? JSONDecoder().decode(Report.self, from: data)
    }

    static func loadLedger(from defaults: UserDefaults) -> Ledger {
        let raw = defaults.dictionary(forKey: UserDefaultsKeys.lessonFileSweepLedger) as? [String: Double] ?? [:]
        return Ledger(
            storeIdentifier: defaults.string(forKey: UserDefaultsKeys.lessonFileSweepLedgerStore),
            firstSeen: raw.mapValues { Date(timeIntervalSinceReferenceDate: $0) }
        )
    }

    static func saveLedger(_ ledger: Ledger, to defaults: UserDefaults) {
        defaults.set(
            ledger.firstSeen.mapValues(\.timeIntervalSinceReferenceDate), forKey: UserDefaultsKeys.lessonFileSweepLedger
        )
        defaults.set(ledger.storeIdentifier, forKey: UserDefaultsKeys.lessonFileSweepLedgerStore)
    }

    private static func log(_ report: Report, waiting: Int) {
        let found = ByteCountFormatter.string(fromByteCount: report.unreferencedBytes, countStyle: .file)
        let moved = ByteCountFormatter.string(fromByteCount: report.trashedBytes, countStyle: .file)
        logger.notice("""
            Lesson files sweep: \(report.unreferencedFiles, privacy: .public) files (\(found, privacy: .public)) \
            no record uses; moved \(report.trashedFiles, privacy: .public) (\(moved, privacy: .public)) \
            to the Trash; \(waiting, privacy: .public) waiting out the week; \
            \(report.notDownloaded, privacy: .public) not downloaded, left alone\
            \(report.heldBack ? "; held back: no record points at any file" : "", privacy: .public)
            """)
    }
}
