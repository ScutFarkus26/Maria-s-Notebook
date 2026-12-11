// swiftlint:disable file_length
import CoreData
import CryptoKit
import Foundation
import OSLog
import SQLite3

// MARK: - Schema Version Guard
//
// Core Data will happily lightweight-migrate a store *backwards*. Point an
// older build at a store written by a newer one and — with
// `NSMigratePersistentStoresAutomaticallyOption` and
// `NSInferMappingModelAutomaticallyOption` both set, as `makeStoreDescription`
// sets them — it infers a reverse mapping and drops every table the older
// model does not know about.
//
// That is not hypothetical. On 2026-08-25 an Aug-14 archive build opened the
// shared container's `private.sqlite` and logged:
//
//     Migration: CloudKit tables detected. Adding migration statements for
//     removed table: ZGUARDIAN … ZALBUMBOOKMARK
//
// while two newer instances had the same file open. Their next store access
// failed with `NSCocoaErrorDomain 256` / `NSSQLiteErrorDomain 1`, the CloudKit
// mirroring delegate died, and one of them aborted inside
// `container.share(_:to:)` — see `ClassroomShareAttach.shareOffMain`.
//
// Note the model is versioned by *content*, not by name: both builds shipped a
// model with the same version name (then "MariasNotebook 2"), because the single
// `.xcdatamodel` is edited in place. Names cannot be trusted, so this guard
// keys off an explicit monotonic stamp instead.

nonisolated extension CoreDataStack {

    private static var schemaLogger: Logger { Logger.coreDataSchemaVersion }

    /// Monotonic stamp for the compiled Core Data model.
    ///
    /// **Bump this in the same commit as any change to
    /// `CosmicDaybook.xcdatamodeld`.** `CoreDataSchemaVersionTests` fails when
    /// the model's entity hashes change without a bump, so it cannot silently
    /// drift the way the model's *name* has.
    ///
    /// Written into every on-disk store under ``schemaVersionMetadataKey``. A
    /// build whose value is lower than the stamp it finds refuses to open that
    /// store rather than migrating it down — see
    /// ``verifyStoreIsNotFromNewerBuild(storeURL:)``.
    ///
    /// Version history:
    /// - `1` — first version to carry a stamp (Albums entities + `Guardian`).
    /// - `2` — `AttendanceRecord.recordedBy`/`modifiedAt` (assistant attribution)
    ///   and `Note.attendanceRecordID` (string-FK twin of the `attendanceRecord`
    ///   relationship, backfilled by `AttendanceNoteLinkBackfill` ahead of the
    ///   relationship's removal when attendance moves to the shared store).
    /// - `3` — `AttendanceRecord` moves to the shared store so an assistant can
    ///   write it, and the `AttendanceRecord.notes` ↔ `Note.attendanceRecord`
    ///   relationship is deleted (it would cross store configurations).
    ///   `Note.attendanceRecordID` is now the only link.
    /// - `4` — `AttendanceRecord.recordedByID`/`recordedByName`: which person
    ///   marked a record, not just which role. Two assistants both stamp
    ///   "assistant", so the role alone stops answering the question.
    /// - `5` — `ScheduledMeeting.purpose`: what a booked-but-unheld conference is
    ///   about, so a meeting scheduled over MCP carries its reason onto the
    ///   Today agenda instead of arriving as a bare date.
    /// - `6` — `Lesson.isKeyLesson`: the milestone flag the Three-Year View
    ///   filters on, so a child's grid shows key lessons rather than every
    ///   sub-step. Additive Boolean, default NO.
    /// - `7` — `OrderItem`: a link the guide asks the office to order, followed
    ///   through asked for / confirmed / received. New private-store entity.
    /// - `8` — `AttendanceRecord.note`: the day's attendance note, on the shared
    ///   record so the guide and an assistant both read and write it. It used to
    ///   be a private `Note` linked by `attendanceRecordID`, which an assistant
    ///   could never see; `AttendanceNoteMove` carries those onto the record.
    /// - `9` — the two-zone classroom share. New `AttendanceDayLock` (shared: a
    ///   locked day's row, replacing the `Attendance.locked.<date>` iCloud
    ///   setting so an assistant sees locks too), and the Student ↔
    ///   StudentTrackEnrollment relationship removed (it pulled tracks, steps
    ///   and lessons into any share a student joined; `studentID` remains).
    ///   The Shared configuration shrinks from 33 entity types to 5.
    /// - `10` — `AttendanceRecord.markedAt`: when the current status was set,
    ///   so a tardy reads "8:40" even after a later note edit moves
    ///   `modifiedAt`. Additive optional Date on the shared entity.
    /// - `11` — `AttendanceRecord.leftAt`: when a Left Early child went home,
    ///   so leaving early no longer overwrites the arrival in `markedAt`.
    ///   Additive optional Date on the shared entity.
    /// - `12` — the front-desk attendance email. New shared `AttendanceEmailSend`
    ///   (a day's email went: when, and who sent it) and `AttendanceEmailSettings`
    ///   (the guide's recipients and report format, so an assistant's email
    ///   matches), both in the classroom share. Additive entities.
    /// - `13` — `AttendanceRecord.leavesAt`: when a child is due to be picked
    ///   up early ("leaves 1:30"), set ahead from the tile's menu so the guide
    ///   and every assistant see it and the Assistant can remind. Additive
    ///   optional Date on the shared entity.
    /// - `14` — `AttendanceRecord.returnedAt` and `statusBeforeLeavingRaw`: a
    ///   child who left early and came back ("out 11:15–12:40"). Back in
    ///   Class returns them to present or late, whichever they were, keeping
    ///   the arrival and the trip. Additive optional attributes on the shared
    ///   entity.
    /// - `15` — Restock. `Supply`, `SupplyTransaction` and `OrderItem` move into
    ///   the classroom share (configuration only: the digest alone wouldn't
    ///   move, and an older build opening the shared store would drop their
    ///   new tables). `Supply.levelRaw`, `sourceRaw`, `urlString` and
    ///   `levelChangedAt` / `ByID` / `ByName`: a staple's level (Stocked, Low,
    ///   Out), where it comes from, its product link and who set it.
    ///   `OrderItem.sourceRaw`, `supplyID`, `addedByID` / `addedByName`: a need
    ///   from the office or to order, the staple it restocks, who added it.
    ///   Additive attributes, each optional or with a default.
    /// - `16` — `ClassroomPerson` (shared): the name each person goes by, one row
    ///   per CloudKit record name, looked up when a line is worded (`ClassroomNames`)
    ///   so a rename reaches old entries. Additive entity.
    /// - `17` — `SupplyTransaction.changedByID` (shared): who set a staple's
    ///   level, by CloudKit record name, so its history names them as they go
    ///   by now, not only as stamped in `reason` (`RestockHistoryLine`).
    ///   Additive optional String, default empty.
    /// - `18` — how the day's attendance goes to the school (shared):
    ///   `AttendanceEmailSettings.sendMethodRaw` ("email" or "parentLocker",
    ///   default "email") and `parentLockerSite`, `AttendanceEmailSend.channelRaw`
    ///   (default "email"), and `Student.parentLockerID`, a child's match on the
    ///   school's ParentLocker site. Additive attributes, each optional or with
    ///   a default.
    /// - `19` — `TodoItem.tideLink` (private): the Tide action a to-do is shared
    ///   with (plan "Simplify the app", Phase 10; `Services/Tide/`). Additive
    ///   optional String.
    /// - `20` — Schedules (shared): `TimetableLane` (our class, the adolescent
    ///   room, the guide, Morah Devora), `TimetableBlock` (a lane's weekly or
    ///   one-off block, with the days it applies), `TimetableChange` (one day's
    ///   change: cancelled, changed or out) and `TimetableBooking` (a planned
    ///   lesson trimmed to its day, time and children, with no text, so the
    ///   Assistant can show who is with the guide). Four additive entities in
    ///   the classroom share, written only on the guide's devices
    ///   (`TimetableService`, `ScheduleBookingPublisher`).
    /// - `21` — `Student.bornAfterSunset` (shared): the "Born after sunset"
    ///   switch that moves a child's Hebrew birthday one day on, since a
    ///   Hebrew date begins at sunset. The Hebrew date itself is worked out
    ///   from `birthday` wherever it's shown, never stored. Additive optional
    ///   Boolean, default NO.
    /// - `22` — `LessonAttachment.modifiedAt` (private): when a lesson file, its
    ///   name or its note last changed, so a replaced file reads "Updated"
    ///   (plan "Lesson file attachments"; `LessonAttachmentService`). Additive
    ///   optional Date; older records read it as `attachedAt`.
    /// - `23` — the track entities leave the private store (plan "Retire the
    ///   track entities", Phase 3): `Track`, `TrackStep`, `SequenceTrack` and
    ///   `StudentTrackEnrollment` stay in the model as dormant tombstones in
    ///   no store (`dormantTombstoneEntities`; deleting them would have
    ///   truncated the store's persistent history), and `trackID` and
    ///   `trackStepID` on `LessonPresentation`, `LessonAssignment` and
    ///   `WorkModel`, and `Note.studentTrackEnrollmentID`, are dropped.
    ///   Nothing has written them since the Phase 1 build, and a child's
    ///   standing on a sequence is read from her presentations
    ///   (`SequenceStanding`). A note that hung on an enrollment is read before
    ///   the store migrates and moved onto the enrollment's child after
    ///   (`EnrollmentNoteOwners`).
    /// - `24` — `WorkCheckIn.durationMinutes` (private): how long a practice
    ///   lasted, now that practice sessions fold into check-ins (plan "Simplify
    ///   the app, round two", Phase 2; `PracticeCheckInCopy`). Additive
    ///   optional Integer 16; nil for every check-in made before it.
    /// - `25` — plan "Domain logic fixes", Phase 1: storage only, every field
    ///   optional or defaulted. Private: `WorkModel.assignmentID` and
    ///   `isSharedRow` (which copies belong to one assignment, and the row a
    ///   group shares), `LessonPresentation.needsPractice`,
    ///   `needsAnotherPresentation` and `manuallyUnblocked` (one child's
    ///   facts on her own row; optional Booleans with no default, so nil reads
    ///   as "not set here" and falls back to the group record),
    ///   `Guardian.personID` (a sibling's copy of the same parent), and a new
    ///   entity `LevelChange` (a child's level history). Shared:
    ///   `AttendanceEmailSettings.classroomTimeZoneID`, `sessionFirstDay` and
    ///   `sessionLastDay` (the classroom's time zone and the school session's
    ///   first and last days). Additive attributes and one additive entity.
    /// - `26` — plan "Library essentials", Step 3 (strands as records), all
    ///   private and every field optional or defaulted: new entities `Strand`
    ///   (an area's sub-area as a record, with its place among the area's
    ///   strands and its "whole class for now" switch), `StrandPick` (a
    ///   child's current Up next strand per subject, moved from iCloud
    ///   key-value storage) and `ParshaConnection` (a lesson's tie to a parsha
    ///   or chag, to-one `lesson` with the to-many inverse
    ///   `Lesson.parshaConnections`, nullify both ways), and on `Lesson`
    ///   `strandID` and `isTeacherNote`. Additive: three entities, two
    ///   attributes and one relationship pair.
    /// - `27` — plan "Lessons essentials", step 8, private and optional or
    ///   defaulted: `LessonPresentation.outcome` (how the lesson went for that
    ///   child when it was recorded: `hadIt` or `practising`; nil on every
    ///   older row, which reads as before), and the new entity `UpNextMark`
    ///   (one of Up next's marks under its ledger key: Not ready, held, moved,
    ///   Not given, counts as, written; moved from iCloud key-value storage,
    ///   a cleared one kept with `removedAt`). Additive: one entity, one
    ///   attribute.
    /// - `28` — plan "Meeting rhythm and work chart" (shared, additive):
    ///   `Student.meetingRhythmDays`, how often the guide meets the child, in
    ///   school days. Optional Integer 16: nil is the default for her
    ///   (`MeetingRhythm`), 0 is Off. Due is worked out from her last held
    ///   meeting, never stored.
    /// - `29` — plan "Work page" (private, additive): `Lesson.nickname` (what
    ///   the guide calls the lesson with the children) and
    ///   `Lesson.practiceLine` (a short instruction to the child), both
    ///   optional String, nil on every older row. The printed work list reads
    ///   them (`WorkPrintLine`).
    nonisolated static let currentSchemaVersion = 29

    /// Store-metadata key holding the writing build's ``currentSchemaVersion``.
    nonisolated static let schemaVersionMetadataKey = "MNSchemaVersion"

    // MARK: - Model Digest

    /// Stable digest of a model's entity version hashes.
    ///
    /// `entityVersionHashesByName` is exactly what Core Data compares when it
    /// decides whether a store needs migrating, so any schema edit that would
    /// trigger a migration also changes this digest — and any edit that would
    /// not (renaming a fetch request, moving an entity in the editor) leaves it
    /// alone. That makes it the right tripwire for "the model changed but
    /// nobody bumped ``currentSchemaVersion``".
    ///
    /// Which store each entity lives in is schema too, and the hashes don't
    /// see it: schema 15 moved Restock into the classroom share by
    /// configuration alone, and an older build opening the shared store would
    /// have dropped its new tables. So the sorted Shared and Private entity
    /// lists are part of the digest.
    nonisolated static func modelSchemaDigest(_ model: NSManagedObjectModel) -> String {
        var lines = model.entityVersionHashesByName
            .sorted { $0.key < $1.key }
            .map { "\($0.key):\($0.value.base64EncodedString())" }
        for configuration in [sharedConfiguration, privateConfiguration] {
            let names = (model.entities(forConfigurationName: configuration) ?? []).compactMap(\.name).sorted()
            lines.append("\(configuration)=\(names.joined(separator: ","))")
        }
        let joined = lines.joined(separator: "\n")
        return SHA256.hash(data: Data(joined.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    // MARK: - Pre-Load Preparation

    /// Prepares every on-disk SQLite store for `loadPersistentStores`.
    ///
    /// Order matters. ``cleanOrphanEntityMetadata(storeURL:model:)`` exists to
    /// help a *forward* migration succeed by clearing metadata for entities the
    /// model has dropped. Run against a store from a newer build it would do
    /// the opposite favour — smoothing the path for the destructive backwards
    /// migration this guard exists to prevent. So the guard runs first, and the
    /// stamp goes on last — and only on a store that isn't about to migrate:
    /// stamped first, a store whose migration then failed would claim this
    /// build's format while still holding the old one.
    ///
    /// Everything here but the checks edits the store file, so it needs the
    /// files to this copy of the app (`surgeryAllowed`, from the store lock).
    /// Without them the routine repairs are skipped; a store that must
    /// migrate (or be moved aside) isn't opened at all.
    /// - Returns: store URL → rollback-copy URL, for every store this pass was
    ///   about to migrate. The caller restores these if the load still fails,
    ///   so a failed recovery attempt leaves the user exactly where they began.
    @discardableResult
    static func prepareStoresForLoad( // swiftlint:disable:this cyclomatic_complexity function_body_length
        container: NSPersistentContainer,
        model: NSManagedObjectModel,
        surgeryAllowed: Bool = true
    ) throws -> [URL: URL] {
        var backups: [URL: URL] = [:]

        for description in container.persistentStoreDescriptions {
            guard let url = description.url, description.type == NSSQLiteStoreType else { continue }
            // A restore that couldn't put the notebook back left it in a folder
            // beside the stores: opening here would make an empty one over it.
            if let folder = unfinishedRestoreFolder(in: url.deletingLastPathComponent()) {
                throw CoreDataStackError.restoreUnfinished(folderName: folder)
            }
            // A file Core Data hasn't built yet loads as a new store, and has
            // nothing to check, migrate, repair or stamp (`restampSchemaVersion`
            // stamps it once loaded). Leave it alone: even reading its metadata
            // can break it (`isUnbuiltStore`).
            if isUnbuiltStore(storeURL: url) { continue }
            try verifyStoreIsNotFromNewerBuild(storeURL: url)

            // Migration is in-place and irreversible, and both cleanups below
            // edit the file. Copy it first, and only attempt the newer repair
            // when that copy exists.
            let migrating = storeNeedsMigration(
                storeURL: url,
                configuration: description.configuration,
                model: model
            )
            if migrating && !surgeryAllowed {
                let name = url.lastPathComponent
                schemaLogger.error("\(name, privacy: .public) needs migrating while another copy has it open")
                throw CoreDataStackError.storeInUseByAnotherCopy
            }
            #if !ASSISTANT_APP
            // Schema 23 drops the track enrollments and the note column that
            // named one. Read whose each such note is while the file still
            // has them; the launch pass moves the notes onto those children.
            if migrating && description.configuration != sharedConfiguration {
                EnrollmentNoteOwners.stashOwners(readingStoreAt: url)
            }
            #endif
            let backup = migrating
                ? backUpStoreBeforeMigration(storeURL: url, model: model, options: surgeryOptions(for: description))
                : nil
            if let backup { backups[url] = backup }

            // A store whose metadata claims compatibility can still be missing
            // columns (metadata rewritten by a half-finished migration). Core
            // Data won't migrate it — the hashes say there is nothing to do —
            // so catch the lie here. Migrating stores skip this: their
            // migration rebuilds the schema anyway.
            if !migrating {
                // The physical check walks PRAGMA table_info for every table.
                // Skip it when this exact (model, on-disk DDL) pair has already
                // been verified — see `schemaCoherenceKey(storeURL:model:)`.
                let coherenceKey = schemaCoherenceKey(storeURL: url, model: model)
                if let coherenceKey, isSchemaCoherenceVerified(storeURL: url, key: coherenceKey) {
                    schemaLogger.debug("\(url.lastPathComponent, privacy: .public): physical schema already verified")
                } else {
                    let findings = incoherentSchemaFindings(
                        storeURL: url,
                        configuration: description.configuration,
                        model: model
                    )
                    if findings.isEmpty {
                        if let coherenceKey {
                            recordSchemaCoherenceVerified(storeURL: url, key: coherenceKey)
                        }
                    } else if description.configuration == sharedConfiguration {
                        #if ASSISTANT_APP
                        // An assistant's shared store holds her marks not yet
                        // sent; moving it aside would lose them without a
                        // word. Her startup screen says so and offers the
                        // rebuild instead.
                        throw CoreDataStackError.storeSchemaIncoherent(
                            storeName: url.lastPathComponent,
                            detail: findings.sorted().joined(separator: ", ")
                        )
                        #else
                        // The shared store mirrors the CloudKit shared
                        // database; a rebuilt store re-imports from the server.
                        // Only an empty one is moved aside: a notebook joined
                        // to someone else's classroom keeps its marks and
                        // name rows there, perhaps not yet sent, and the
                        // error screen's Re-download says so where this
                        // rebuild said nothing (bug hunt 2026-11-02, #52).
                        if storeHoldsRows(storeURL: url, configuration: description.configuration, model: model) {
                            throw CoreDataStackError.storeSchemaIncoherent(
                                storeName: url.lastPathComponent,
                                detail: findings.sorted().joined(separator: ", ")
                            )
                        }
                        // Moving it aside under another copy would pull it
                        // from under that copy's connection.
                        guard surgeryAllowed else { throw CoreDataStackError.storeInUseByAnotherCopy }
                        quarantineIncoherentStore(storeURL: url, findings: findings)
                        #endif
                    } else {
                        // Never silently rebuild the store that holds the
                        // user's primary data — surface it instead.
                        throw CoreDataStackError.storeSchemaIncoherent(
                            storeName: url.lastPathComponent,
                            detail: findings.sorted().joined(separator: ", ")
                        )
                    }
                }
            }

            guard surgeryAllowed else {
                let skipMsg = "\(url.lastPathComponent): another copy of the app has it open, " +
                    "so the routine store repairs and the schema stamp wait for a launch that has it alone"
                schemaLogger.notice("\(skipMsg, privacy: .public)")
                continue
            }
            cleanOrphanEntityMetadata(storeURL: url, model: model, configuration: description.configuration)
            // A counter below an occupied Z_PK makes the next insert fail
            // outright; raise any that are behind before Core Data reads them.
            raiseStalePrimaryKeyCounters(storeURL: url)
            if backup != nil {
                cleanDanglingCloudKitMetadata(storeURL: url)
                dedupeCloudKitMetadataForDuplicatedEntities(storeURL: url)
                logCloudKitMetadataShape(storeURL: url)
            }

            // A migrating store is stamped after it loads (`restampSchemaVersion`).
            if !migrating {
                stampSchemaVersion(storeURL: url)
            }
        }

        return backups
    }

    /// True when `storeURL` is a file Core Data hasn't built a store in yet:
    /// SQLite opens it, and it has no tables. That's what
    /// `destroyPersistentStore` leaves (it empties the file rather than
    /// removing it). The Assistant's sample class reopened one each new day
    /// until it began removing the files too (82309223); this keeps any
    /// other emptied file from failing the same way.
    ///
    /// Asked of SQLite, read-only, never of Core Data: on iOS 26, reading
    /// such a file's metadata (`metadataForPersistentStore`) writes Core
    /// Data's bookkeeping tables into it and no entity tables, and the load
    /// then takes it for a built store and fails ("Can't find table for
    /// entity …"), 2026-10-10. iOS 27 and macOS 27 don't, but the Assistant
    /// runs on iOS 26 phones. Left alone, it loads as a new store.
    static func isUnbuiltStore(storeURL: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: storeURL.path) else { return false }
        var handle: OpaquePointer?
        guard sqlite3_open_v2(storeURL.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              let handle else {
            if handle != nil { sqlite3_close(handle) }
            return false
        }
        defer { sqlite3_close(handle) }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT 1 FROM sqlite_master LIMIT 1", -1, &statement, nil) == SQLITE_OK,
              let statement else { return false }
        defer { sqlite3_finalize(statement) }
        return sqlite3_step(statement) == SQLITE_DONE
    }

    // MARK: - Physical Schema Coherence Cache
    //
    // `incoherentSchemaFindings` exists because store *metadata* can lie about
    // the physical schema (a half-finished migration by another build). The
    // physical schema itself cannot lie: every table and index is one row of
    // `sqlite_master` with its CREATE statement, so a digest of those rows
    // identifies the on-disk DDL exactly. "This model digest was verified
    // against this schema digest" is therefore a sound reason to skip the
    // per-table `PRAGMA table_info` walk — a later migration, repair, or
    // quarantine changes one half of the key or the other. Row writes, WAL
    // checkpoints, and CloudKit imports do not.
    //
    // Not `PRAGMA schema_version`: Core Data bumps it by roughly one per entity
    // on every launch (transient DDL that leaves `sqlite_master` unchanged), so
    // a key built on it never matched twice.

    nonisolated static let schemaCoherenceDefaultsKeyPrefix = "CoreDataStack.schemaCoherenceVerified."

    /// SHA-256 over the store's tables and indexes (`sqlite_master` type, name,
    /// and CREATE statement, ordered), or `nil` when the file is missing or
    /// cannot be opened — in which case the caller runs the full check and
    /// caches nothing.
    nonisolated static func sqliteSchemaDigest(storeURL: URL) -> String? {
        guard FileManager.default.fileExists(atPath: storeURL.path) else { return nil }
        var handle: OpaquePointer?
        guard sqlite3_open_v2(storeURL.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              let handle else {
            if handle != nil { sqlite3_close(handle) }
            return nil
        }
        defer { sqlite3_close(handle) }

        let sql = "SELECT type, name, sql FROM sqlite_master " +
            "WHERE type IN ('table', 'index') ORDER BY type, name"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else { return nil }
        defer { sqlite3_finalize(statement) }

        var hasher = SHA256()
        var rows = 0
        while sqlite3_step(statement) == SQLITE_ROW {
            for column: Int32 in 0..<3 {
                if let text = sqlite3_column_text(statement, column) {
                    hasher.update(data: Data(String(cString: text).utf8))
                }
                hasher.update(data: Data([0x1F]))
            }
            hasher.update(data: Data([0x0A]))
            rows += 1
        }
        // An empty file that SQLite happily "opens" is a store Core Data has
        // not built yet; leave it uncached so the first real launch verifies it.
        guard rows > 0 else { return nil }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Identity of the (compiled model, on-disk DDL) pair the physical check
    /// would compare. Equal keys mean an equal answer.
    nonisolated static func schemaCoherenceKey(storeURL: URL, model: NSManagedObjectModel) -> String? {
        guard let schema = sqliteSchemaDigest(storeURL: storeURL) else { return nil }
        return "\(modelSchemaDigest(model))|schema=\(schema)"
    }

    nonisolated static func isSchemaCoherenceVerified(
        storeURL: URL,
        key: String,
        defaults: UserDefaults = .standard
    ) -> Bool {
        defaults.string(forKey: schemaCoherenceDefaultsKeyPrefix + storeURL.lastPathComponent) == key
    }

    nonisolated static func recordSchemaCoherenceVerified(
        storeURL: URL,
        key: String,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(key, forKey: schemaCoherenceDefaultsKeyPrefix + storeURL.lastPathComponent)
    }

    // MARK: - Guard

    /// Throws ``CoreDataStackError/storeFromNewerBuild(storeName:storeVersion:appVersion:)``
    /// when `storeURL` was last written by a build with a higher
    /// ``currentSchemaVersion`` than this one.
    ///
    /// Fails **open** on an unreadable or unstamped store: a store written
    /// before this guard shipped carries no stamp, and a metadata read that
    /// fails outright is a problem `loadPersistentStores` reports with a better
    /// message than anything this function could invent.
    static func verifyStoreIsNotFromNewerBuild(storeURL: URL) throws {
        guard FileManager.default.fileExists(atPath: storeURL.path) else { return }

        let metadata: [String: Any]
        do {
            metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: storeURL)
        } catch {
            let msg = "Could not read schema stamp from \(storeURL.lastPathComponent): " +
                "\(error.localizedDescription)"
            schemaLogger.warning("\(msg, privacy: .public)")
            return
        }

        guard let stamped = metadata[schemaVersionMetadataKey] as? Int else { return }
        guard stamped > currentSchemaVersion else { return }

        let msg = "Refusing to open \(storeURL.lastPathComponent): schema stamp \(stamped) " +
            "is newer than this build's \(currentSchemaVersion). Opening it would " +
            "lightweight-migrate the store backwards and drop data."
        schemaLogger.fault("\(msg, privacy: .public)")
        throw CoreDataStackError.storeFromNewerBuild(
            storeName: storeURL.lastPathComponent,
            storeVersion: stamped,
            appVersion: currentSchemaVersion
        )
    }

    // MARK: - Stamping

    /// Records ``currentSchemaVersion`` in the store's on-disk metadata.
    ///
    /// Called before `loadPersistentStores`, while no coordinator of ours holds
    /// the file, so the write lands immediately rather than waiting for a save.
    /// Existing metadata keys are preserved — only ours is added.
    static func stampSchemaVersion(storeURL: URL) {
        guard FileManager.default.fileExists(atPath: storeURL.path) else { return }

        do {
            var metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(
                type: .sqlite,
                at: storeURL
            )
            guard (metadata[schemaVersionMetadataKey] as? Int) != currentSchemaVersion else { return }
            metadata[schemaVersionMetadataKey] = currentSchemaVersion
            try NSPersistentStoreCoordinator.setMetadata(metadata, type: .sqlite, at: storeURL)
            let msg = "Stamped \(storeURL.lastPathComponent) with schema version \(currentSchemaVersion)"
            schemaLogger.info("\(msg, privacy: .public)")
        } catch {
            // Non-fatal: an unstamped store just isn't protected yet, and the
            // next launch tries again.
            let msg = "Could not stamp \(storeURL.lastPathComponent): \(error.localizedDescription)"
            schemaLogger.warning("\(msg, privacy: .public)")
        }
    }

    /// Re-applies the stamp after a successful load.
    ///
    /// ``stampSchemaVersion(storeURL:)`` alone is not enough for two launches:
    /// one that *creates* a store (no file existed pre-load, so there was
    /// nothing to stamp) and one that *migrates* a store (lightweight migration
    /// rewrites store metadata, dropping the pre-load stamp — precisely the
    /// launch after which the store is newest and most in need of the guard).
    /// A migrating store isn't stamped before it loads at all, so this is
    /// where it gets its stamp.
    ///
    /// `writingToDisk` false (another copy of the app has the files) keeps
    /// the stamp to the coordinator's copy, which its next save writes out.
    static func restampSchemaVersion(in container: NSPersistentContainer, writingToDisk: Bool = true) {
        let coordinator = container.persistentStoreCoordinator
        for store in coordinator.persistentStores where store.type == NSSQLiteStoreType {
            guard let url = store.url else { continue }
            var metadata = store.metadata ?? [:]
            guard (metadata[schemaVersionMetadataKey] as? Int) != currentSchemaVersion else { continue }
            metadata[schemaVersionMetadataKey] = currentSchemaVersion

            // Keep the coordinator's in-memory copy in step, so its next save
            // writes the stamp back out rather than over it…
            coordinator.setMetadata(metadata, for: store)
            guard writingToDisk else { continue }

            // …and put it on disk now. `setMetadata(_:for:)` defers the write
            // to that next save, which on a launch that only reads may never
            // come — leaving the store unprotected until some later session
            // happens to stamp it pre-load.
            do {
                try NSPersistentStoreCoordinator.setMetadata(metadata, type: .sqlite, at: url)
            } catch {
                let msg = "Could not persist schema stamp for \(url.lastPathComponent): " +
                    "\(error.localizedDescription)"
                schemaLogger.warning("\(msg, privacy: .public)")
            }
        }
    }
}
