import Foundation
import CoreData
import SwiftUI
import OSLog

/// Handles the initial setup and database migrations for the app.
/// Moves heavy synchronous work off the main UI rendering flow of the App struct.
@Observable
final class AppBootstrapper {
    private static let logger = Logger.bootstrapper

    enum State {
        case idle
        case initializingContainer
        case migrating
        case ready
    }
    
    private(set) var state: State = .idle
    
    static let shared = AppBootstrapper()
    private init() {}
    
    func setState(_ newState: State) {
        state = newState
    }
    
    func bootstrap(coreDataStack: CoreDataStack) async {
        guard state == .idle else { return }
        state = .migrating

        let context = coreDataStack.viewContext

        let startTime = Date()
        let bootstrapInterval = LaunchSignposts.begin("Bootstrap")
        Self.logger.info("Bootstrap: Starting startup checks...")

        // Activate the iCloud ubiquity container in the background so the
        // "Cosmic Daybook" folder appears in Finder / Files.app at launch, and
        // keep its URL for the managed document folders, which read it from
        // then on instead of asking on the main thread (it is asked for again
        // whenever the iCloud identity changes; see UbiquityContainerCache).
        // Apple requires this call off the main thread; it can block briefly
        // while the container is set up for the first time.
        UbiquityContainerCache.shared.startRefreshing()

        let earlySetup = LaunchSignposts.begin("EarlySetup")
        performEarlySetup(context: context)
        LaunchSignposts.end("EarlySetup", earlySetup)

        // 5. Signal UI (allow first render; heavy migrations continue in background)
        let routerStart = Date()
        AppRouter.shared.refreshPlanningInbox()
        let routerElapsed = Self.formatSeconds(Date().timeIntervalSince(routerStart))
        Self.logger.info("Bootstrap: Router refresh completed in \(routerElapsed)")
        
        let totalElapsed = Self.formatSeconds(Date().timeIntervalSince(startTime))
        Self.logger.info("Bootstrap: Initial phase complete in \(totalElapsed)")
        LaunchSignposts.end("Bootstrap", bootstrapInterval)
        // Attendance to ParentLocker, when the guide picked it: before the
        // first screens, which show its line (one Keychain read; it sends
        // nothing until arrival closes).
        Self.startParentLockerSync(on: coreDataStack)
        state = .ready
        LaunchSignposts.event("UIReady")

        // 5.5. Initialize post-sync deduplication coordinator — in the one copy
        // of the app that had the store files to itself at launch. A second copy
        // (the Mac can run several) leaves duplicate cleanup and the launch
        // repairs to that one, so two copies never fold the same rows.
        if CoreDataStack.isPrimaryProcess {
            DeduplicationCoordinator.shared.persistentContainer = coreDataStack.container
        }

        // 5.6. Start the orphan guard, which puts each classroom record this
        // device creates into the classroom share as it is saved.
        SharedStoreOrphanGuard.shared.start(coreDataStack: coreDataStack)

        // 5.7. Schedules: the guide's planned lessons go into the classroom
        // share as bookings (day, time, children; never a lesson's name), so
        // the Daybook Assistant shows who is with him. After the orphan guard,
        // which shares the new bookings as they're saved.
        Self.startBookingPublisher(on: coreDataStack)

        // 6. Run heavy migrations and dedup in the background to avoid UI stalls
        // IMPORTANT: Delay background migrations to let the initial SwiftUI render complete.
        // Without this delay, background DB operations compete with @FetchRequest evaluations
        // and TodayViewModel.reload() for the persistent store coordinator, causing the
        // main thread to block in AG::Subgraph::update() (spinning beach ball).
        Task.detached(priority: .utility) { [coreDataStack] in
            try? await Task.sleep(for: .seconds(3))
            await AppBootstrapper.runPostLaunchMigrations(coreDataStack: coreDataStack)

            // Occasionally purge months-old persistent history that the CloudKit
            // mirroring delegate has provably exported (export-date gated; see
            // PersistentHistoryProcessor.purgeOldHistory for the safety rules).
            if let processor = await MainActor.run(body: { coreDataStack.historyProcessor }) {
                await processor.purgeOldHistory()
            }

            // Lesson files no record uses any more go to the Trash, at most
            // weekly, on the Mac (LessonFileOrphanSweep has the safety rules).
            await LessonFileOrphanSweep.runIfDue(coreDataStack: coreDataStack)
        }
    }

    private func performEarlySetup(context: NSManagedObjectContext) {
        // Seed built-in templates (first launch or after restore)
        BuiltInTemplateSeeder.seedIfNeeded(context: context)
    }

    /// A second copy of the app (the Mac can run several) takes over duplicate
    /// cleanup and sharing new classroom records once it has the store files
    /// to itself: the copy that had that job has quit. Primary was otherwise
    /// decided once, at launch, so relaunching the installed app beside a
    /// Debug run left it a second copy all day (2026-10-05 review).
    static func takeOverIfAlone(coreDataStack: CoreDataStack) {
        guard CoreDataStack.isSecondaryProcess, CoreDataStack.promoteToPrimaryIfAlone() else { return }
        logger.notice("The other copy of the app has quit: this one now runs duplicate cleanup and shares new records")
        DeduplicationCoordinator.shared.persistentContainer = coreDataStack.container
        SharedStoreOrphanGuard.shared.flushPendingIfPossible()
    }

    /// When the launch counts the notebook as caught up with iCloud without
    /// an import: now, when iCloud sync is turned off (nothing is on its way
    /// down); otherwise nil, and each store's import watermark decides, even
    /// when CloudKit failed to start this launch.
    nonisolated static func caughtUpWithoutImports(syncPreferred: Bool, now: Date = Date()) -> Date? {
        syncPreferred ? nil : now
    }

    // swiftlint:disable:next function_body_length
    private static func runPostLaunchMigrations(coreDataStack: CoreDataStack) async {
        // Safe mode: the stores didn't open and this session runs on an empty
        // store in memory. The repairs would find nothing, set their done
        // flags and wipe the check-in grace ledger, and the next good launch
        // would skip them for good (bug hunt 2026-11-02, #57).
        guard !DatabaseInitializationService.isInMemorySession() else {
            logger.notice("Post-launch migrations skipped: this session runs on a temporary store")
            return
        }
        let start = Date()
        let migrations = LaunchSignposts.begin("PostLaunchMigrations")
        defer { LaunchSignposts.end("PostLaunchMigrations", migrations) }
        logger.info("Post-launch migrations started")

        // 3.8. Deduplication (CloudKit sync can create duplicates during merge
        // conflicts) runs later in this same sequence via MigrationRunner, on a
        // background context. It used to run here on the view context as well —
        // a second full pass over ~35 entity types whose results the view context
        // then held for the rest of the session.

        // The one-time steps that used to run around here (the May classroom
        // shared→private store move, the PDF folder move, two presentation
        // backfills, the March note-scope repair) were removed on 2026-09-26
        // once every device had long since run them.

        // 3.9. Data integrity repairs (orphaned students on lessons, a pass over the
        // whole table), once a week: when the last run that finished is seven or
        // more days old, or there is none (`MigrationRunner.integrityRepairsDue`;
        // until 2026-11-27, one launch in ten at random). They run first in
        // MigrationRunner's background pass, which records a run once it finishes.
        let includeIntegrityRepairs = MigrationRunner.integrityRepairsDue(
            lastRun: MigrationRunner.integrityRepairsLastRun(), now: Date()
        )

        // The orphan graces act on a missing student or work row only once an
        // import from iCloud that began after it went missing has finished
        // (`ImportWatermark`). Read here, on the main actor, and handed to the
        // background pass as plain dates. With iCloud sync turned off nothing
        // is on its way down, so the notebook counts as caught up now and only
        // the day of grace applies. Not when sync is on but CloudKit didn't
        // start this launch: everything still to come is then on its way, and
        // a missing row must keep waiting (2026-10-05 review).
        let caughtUpNow = caughtUpWithoutImports(syncPreferred: CoreDataStack.syncPreferred(in: .standard))
        let notebookImport = caughtUpNow ?? ImportWatermark.lastImport(into: .notebook, of: coreDataStack)
        let shareImport = caughtUpNow ?? ImportWatermark.lastImport(into: .classroomShare, of: coreDataStack)
        let lastImport: @Sendable (ImportStoreKind) -> Date? = { kind in
            switch kind {
            case .privateStore: return notebookImport
            case .sharedStore: return shareImport
            }
        }
        if CoreDataStack.isPrimaryProcess {
            await MigrationRunner.runIfNeeded(
                coreDataStack: coreDataStack,
                includeIntegrityRepairs: includeIntegrityRepairs,
                lastImport: lastImport
            )
        } else {
            logger.notice("Post-launch: another copy of the app runs the launch repairs")
        }

        // Drop the Claude/OpenAI API keys and model choices the Apple-only AI
        // change left on this device. Once per device, off the main thread;
        // retried if the Keychain refuses, for up to three launches.
        await RetiredAIKeysCleanup.runOffMainThread()

        // The one-time steps below write on the view context and save as one
        // batch; their done flags count only once that batch has saved.
        let viewContext = coreDataStack.viewContext
        runLaunchBatch(
            in: viewContext,
            oneShotFlags: [UserDefaultsKeys.attendanceLocksCarriedOver, UserDefaultsKeys.restockLevelsFromCounts]
        ) {
            // Locked attendance days moved from an iCloud setting to shared lock
            // records (schema 9); carry this device's old ones over, once.
            AttendanceDayLocks.migrateStoredLegacyKeysIfNeeded(in: viewContext)

            // Staples kept as counts before Restock's levels (schema 15) get a level
            // from their count, once, on the Mac only: an iPad that hadn't caught up
            // with the Mac could set a staple restocked there back to Out. On the view
            // context, so the needs it opens join the classroom share when the batch
            // saves.
            #if os(macOS)
            RestockLevelBackfill.runIfNeeded(in: viewContext)
            #endif

            // The front-desk email's settings travel to the assistants in the
            // classroom share (schema 12). Written here only when the share has
            // none yet, and dated in the distant past, so the guide's own row
            // wins when it arrives after a new device's first download; after
            // that only the settings screen's edits change them. This device's
            // preferences may not have caught up with an edit made on another
            // of the guide's devices.
            AttendanceEmail.shareSettingsIfMissing(in: viewContext)
        }

        // A departure recorded on or before her last day finishes its cascade
        // (undated and overdue plans, year plan, her open work) at the first
        // launch after that day; it waits out a first download and saves on its
        // own. On the view context: closing work can write classroom rows.
        if CoreDataStack.isPrimaryProcess, !DatabaseInitializationService.isInMemorySession() {
            StudentDeparture.finishOwedAndSave(in: viewContext)
        }

        // A lesson's old single pages file joins its lesson files, once, on the
        // Mac only (two devices would each make a record of it); it waits out a
        // first download and unsaved edits, and saves lesson by lesson (see
        // PagesSlotMove). After the background repairs, which fold duplicate
        // lessons and carry a duplicate's slot over first.
        #if os(macOS)
        if CoreDataStack.isPrimaryProcess, !DatabaseInitializationService.isInMemorySession() {
            await PagesSlotMove.runIfDue(in: viewContext, firstDownloadPending: FirstDownloadGate.isArmed())
        }
        #endif

        // Classroom records this device created before the classroom share's
        // pin arrived (a new device) go in now, if the share is here. Nothing
        // else is swept in: see SharedStoreOrphanGuard.
        SharedStoreOrphanGuard.shared.flushPendingIfPossible()

        // The front-desk email reminder, if this device has it on: the next
        // school days' requests, without today's once the email has gone.
        await FrontDeskEmailReminder.reschedule(in: coreDataStack.viewContext)
        // From now on it follows sends, settings and days off from iCloud too.
        Self.followFrontDeskReminderImports(in: coreDataStack.viewContext)
        // The monthly parent-report reminder left with Parent Reports
        // (2026-11-21): take back any still waiting.
        RetiredReminders.removePending()

        logger.info("Post-launch migrations finished in \(formatSeconds(Date().timeIntervalSince(start)))")

        // 3.95. iCloud files. Photos kept on this device before note photos
        // moved to iCloud (2026-09-27) join them, once iCloud Drive is on; a
        // no-op once the local folder is empty. Then, on iPhone and iPad, ask
        // iCloud for every file of the app's not yet downloaded, so lesson
        // files, stories and photos open without a network. Both run on a hot
        // device or in Low Power Mode too (the sweep waits by itself, and
        // starts again on the next return to the foreground); they used to be
        // skipped with the search index below.
        await PhotoStorageService.moveLocalPhotosToICloud()
        #if !os(macOS)
        UbiquitousDownloadSweep.shared.start()
        #endif

        // 4. Bring the full-text search index up to date after data is clean.
        await prepareSearchIndex(
            .shared,
            container: coreDataStack.container,
            deferMaintenance: EnergyPolicy.shared.shouldDeferMaintenance
        )
    }

    /// The launch's search-index step. `refresh` reuses the on-disk snapshot
    /// and replays persistent history since it was written; only a missing or
    /// stale snapshot costs a full pass.
    ///
    /// On a hot device or in Low Power Mode the refresh waits for the first
    /// search instead, but the index is still given its container, so that
    /// search builds it. It used to return before the container was set, and
    /// search found nothing until the next launch (bug hunt 2026-10-11 #43).
    static func prepareSearchIndex(
        _ index: SearchIndexService,
        container: NSPersistentContainer,
        deferMaintenance: Bool
    ) async {
        guard !deferMaintenance else {
            logger.notice("Post-launch: search index left for the first search — device hot or in Low Power Mode")
            index.adopt(container)
            return
        }
        let searchIndex = LaunchSignposts.begin("SearchIndexRebuild")
        await index.refresh(container: container)
        LaunchSignposts.end("SearchIndexRebuild", searchIndex)
    }

    /// Runs the launch's one-time view-context steps and saves what they
    /// changed as one batch (with whatever else the view context holds, as
    /// before). Returns whether the batch saved.
    ///
    /// `oneShotFlags` are the steps' done flags: the steps set them as they
    /// run, and they are held back and set only once the save has gone
    /// through. If the save fails, only what the steps changed is undone: rows
    /// they added are dropped and rows they changed go back to their saved
    /// values, so one bad row doesn't stay behind to fail every later save of
    /// the view context, and the guide's unsaved edits aren't rolled back with
    /// it. Their flags stay as they were, so the steps run again next launch
    /// (2026-10-05). The steps only insert and update.
    ///
    /// Nothing runs, and it returns false, in a session on the temporary
    /// in-memory store (safe mode): the steps' flags would count as done on
    /// an empty store (bug hunt 2026-11-02, #57).
    @discardableResult
    static func runLaunchBatch(
        in context: NSManagedObjectContext,
        oneShotFlags: [String],
        defaults: UserDefaults = .standard,
        steps: () -> Void
    ) -> Bool {
        guard !DatabaseInitializationService.isInMemorySession(defaults: defaults) else { return false }
        context.processPendingChanges()
        let pendingBefore = context.insertedObjects.union(context.updatedObjects).union(context.deletedObjects)
        let flagsBefore = oneShotFlags.map { ($0, defaults.object(forKey: $0)) }
        steps()
        context.processPendingChanges()
        let flagsAfter = oneShotFlags.map { ($0, defaults.object(forKey: $0)) }
        for (key, value) in flagsBefore {
            defaults.set(value, forKey: key)
        }
        let inserted = context.insertedObjects.subtracting(pendingBefore)
        let changed = context.updatedObjects.union(context.deletedObjects).subtracting(pendingBefore)

        guard !context.hasChanges || context.safeSave() else {
            for object in inserted {
                context.delete(object)
            }
            for object in changed {
                context.refresh(object, mergeChanges: false)
            }
            context.processPendingChanges()
            let undone = inserted.count + changed.count
            logger.error("Post-launch migrations: the batch didn't save; undid \(undone) row(s), will retry")
            return false
        }
        for (key, value) in flagsAfter {
            defaults.set(value, forKey: key)
        }
        return true
    }

    private static func formatSeconds(_ interval: TimeInterval) -> String {
        interval.formattedAsDuration
    }
}
