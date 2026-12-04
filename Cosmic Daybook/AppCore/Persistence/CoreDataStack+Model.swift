import CoreData
import OSLog

extension CoreDataStack {
    // MARK: - Shared Model

    nonisolated static let modelName = "CosmicDaybook"

    /// Lock-guarded: the launch opens its stores off the main actor
    /// (`CoreDataStack.startOpening`) while tests, Sample Class and the error
    /// screen's restore ask on it, so every read and write of
    /// `_sharedModel` holds `sharedModelLock`, the whole load included
    /// (two first callers must not each load a model).
    nonisolated(unsafe) private static var _sharedModel: NSManagedObjectModel?
    nonisolated private static let sharedModelLock = NSLock()

    /// The one `NSManagedObjectModel` instance this process ever uses.
    ///
    /// Every stack shares it — CloudKit, cached-split, unified, in-memory,
    /// Sample Class. Loading a second copy leaves two `NSEntityDescription`s
    /// claiming each generated class, and Core Data then gives up:
    ///
    ///     warning: Multiple NSEntityDescriptions claim the NSManagedObject
    ///     subclass 'TodoItemEntity' so +entity is unable to disambiguate.
    ///     error: +[TodoItemEntity entity] Failed to find a unique match
    ///
    /// `+entity` returns nil, SwiftUI's `@FetchRequest` builds a request with
    /// no entity, and the app dies on `NSInvalidArgumentException: A fetch
    /// request must have an entity`. A launch where the fallback chain builds
    /// three stacks in a row hit this on 2026-08-25 — which is exactly the
    /// launch that most needed to reach the database-error screen instead.
    ///
    /// Configurations are assigned here, once, because a model becomes
    /// immutable as soon as a coordinator uses it. Stores that want every
    /// entity (unified, in-memory) pass `configuration: nil`, which means the
    /// default configuration — still the model's full entity set.
    nonisolated static func sharedModel() throws -> NSManagedObjectModel {
        sharedModelLock.lock()
        defer { sharedModelLock.unlock() }
        if let existing = _sharedModel { return existing }

        guard let modelURL = Bundle.main.url(forResource: modelName, withExtension: "momd"),
              let cachedModel = NSManagedObjectModel(contentsOf: modelURL) else {
            throw CoreDataStackError.modelNotFound(modelName)
        }
        // Copy: NSManagedObjectModel(contentsOf:) can hand back an instance
        // from its own cache, and assigning configurations would mutate that.
        let model = cachedModel.copy() as! NSManagedObjectModel  // swiftlint:disable:this force_cast
        validateEntityRouting(model: model)
        assignEntitiesToConfigurations(model: model)
        _sharedModel = model
        return model
    }

    // MARK: - Store Configurations

    /// Configuration name for the private (per-teacher) store.
    nonisolated static let privateConfiguration = "Private"
    /// Configuration name for the shared (classroom) store.
    nonisolated static let sharedConfiguration = "Shared"

    // MARK: - Entity Routing

    /// Entities in the classroom share: exactly what the Daybook Assistant
    /// needs to take attendance and keep the room stocked, and nothing else.
    ///
    /// Everything in this list lives in both configurations (see
    /// `assignEntitiesToConfigurations`), so it can sit in the lead guide's
    /// private store and be shared, or arrive in an assistant's shared store.
    /// Every record of these types goes into the one classroom share when it is
    /// created (`SharedStoreOrphanGuard`); nothing sweeps them in later.
    ///
    /// It used to hold 33 types, and the Student ↔ StudentTrackEnrollment
    /// relationship pulled tracks, steps, lessons and other students into any
    /// share a student joined. Since schema 9 the relationship is gone (and
    /// since schema 23 the track entities themselves) and the list was five
    /// (Supply and SupplyTransaction were among the 33, and left it then);
    /// schema 12 added the two front-desk email types, schema 15 brought the
    /// supplies back with the order list, as Restock, schema 16 added the
    /// names people set for themselves, and schema 20 the Schedules
    /// timetables and bookings. Everything else is the guide's own.
    nonisolated static let sharedEntityNames: Set<String> = [
        "Student",
        // The assistant writes attendance, so it lives in the share. Its former
        // Note relationship is a string FK, since a relationship cannot cross
        // stores.
        "AttendanceRecord",
        // The school calendar, so the assistant knows the days off.
        "NonSchoolDay",
        "SchoolDayOverride",
        // The guide's locked days, which the assistant must respect.
        "AttendanceDayLock",
        // The front-desk attendance email (schema 12): who sent each day's,
        // so whoever took the roll sees it went, and the guide's recipients
        // and format, so an assistant's email reads like the guide's.
        "AttendanceEmailSend",
        "AttendanceEmailSettings",
        // Restock (schema 15): staples and their history, and the needs on the
        // office run and the to-order list, which assistants mark and add to.
        // New history rows name their staple by `supplyID` only, so sharing
        // one never takes an already-shared staple along (RestockService).
        "Supply",
        "SupplyTransaction",
        "OrderItem",
        // The name each person goes by (schema 16), so her phone says the
        // guide's name and his devices show each assistant's current one.
        // Each person writes only their own row (`ClassroomNames`).
        "ClassroomPerson",
        // Schedules (schema 20): the lanes, their blocks and one day's
        // changes, and each planned lesson as a booking that carries its day,
        // time and children but no lesson name, so the Assistant can say who
        // is where. Only the guide's devices write them (`TimetableService`,
        // `ScheduleBookingPublisher`); assistants read.
        "TimetableLane",
        "TimetableBlock",
        "TimetableChange",
        "TimetableBooking"
    ]

    /// Entities stored in the private (per-teacher) store and never shared.
    /// Each teacher has their own copy of these records.
    nonisolated static let privateEntityNames: Set<String> = [
        // Classroom-level, but the assistant has no use for them (schema 9).
        "Lesson",
        "LessonAttachment",
        "LessonPresentation",
        "Procedure",
        "Schedule",
        "ScheduleSlot",
        "CommunityTopic",
        "ProposedSolution",
        "CommunityAttachment",
        // Classroom Jobs, retired 2026-11 (plan "Simplify the app, round
        // two", Phase 2): no class, not backed up, but routed so a row any
        // device still has stays, as `PracticeSession` below.
        "ClassroomJob",
        "JobAssignment",
        "NoteTemplate", // retired 2026-11 (round-two Simplify, Phase 4): no class, rows kept
        "MeetingTemplate",
        "TodoTemplate",
        "Resource",
        "GoingOut",
        "GoingOutChecklistItem",
        "CalendarNote",
        "SampleWork",
        "SampleWorkStep",
        "Story",
        "BookClubPacket",
        // What this device's user is in the classroom. Never shared: a row
        // that synced into the share would answer `currentRole` on someone
        // else's device.
        "ClassroomMembership",
        // Teacher-private since the start.
        "Note",
        "NoteStudentLink",
        "WorkModel",
        "WorkStep",
        "WorkCheckIn",
        "WorkParticipantEntity",
        "WorkCompletionRecord",
        // Retired 2026-11 (folded into check-ins by `PracticeCheckInCopy`),
        // but routed on purpose: its rows stay, the copy reads them on every
        // launch, and `Note.practiceSession` still points at it. A tombstone
        // below would drop its table.
        "PracticeSession",
        "LessonAssignment",
        "StudentMeeting",
        "ScheduledMeeting",
        "Project",
        "ProjectSession",
        "ProjectAssignmentTemplate",
        "ProjectRole",
        "ProjectTemplateWeek",
        "ProjectWeekRoleAssignment",
        "Reminder",
        "CalendarEvent",
        "TodoItem",
        "TodoSubtask",
        "TodayAgendaOrder",
        "Issue",
        "IssueAction",
        "DevelopmentSnapshot",
        "PlanningRecommendation",
        "Document",
        "YearPlanEntry",
        "LessonSequenceSettings",
        "ParentCommunication",
        "Guardian",
        // A child's level history (schema 25): the guide's own, like her
        // level's other records; the Assistant reads only the current level.
        "LevelChange",
        // Strands as records (schema 26, plan "Library essentials", Step 3):
        // the library's strands, each child's current Up next strands, and
        // a lesson's ties to parshas and chagim. The guide's own.
        "Strand",
        "StrandPick",
        "ParshaConnection",
        // Up next's marks as records (schema 27, plan "Lessons essentials",
        // step 8): Not ready, holds, moves, Not given, counts as, written.
        "UpNextMark",
        "MeetingWorkReview",
        "StudentFocusItem",
        "DayPad",
        "BookClubSession",
        "BookClubMeeting",
        "LessonRecallCheck",
        "AlbumBookmark",
        "AlbumPageNote",
        "AlbumRecentVisit",
        "AlbumReadingPosition",
        "AlbumHighlight",
        "AlbumPageInk"
    ]

    /// Entities left in the model on purpose, belonging to no store.
    ///
    /// These are the Transition Planner, Work Cycle, Prep Checklist and
    /// Initiative features, removed end to end on 2026-06-11, and the four
    /// track entities, retired at schema 23 (`docs/Plans/Plan - Retire the
    /// track entities.md`). None of them has a Swift class, so nothing reads
    /// or writes them.
    ///
    /// Leaving both stores drops the entity's table on the next migration,
    /// so only an empty type with no relationship from a live one belongs here.
    ///
    /// They stay in the model deliberately. The CloudKit schema is
    /// additive-only, and dropping entities from a mirrored model forces
    /// re-mirroring — the route to the "empty database on launch" failure.
    /// Dormant schema is the cheaper of the two. Deleting an entity from the
    /// model also makes its store's migration truncate persistent history
    /// (every token older than the last save expires), which taking it out of
    /// the store's configuration does not (`TrackEntitiesDropMigrationTests`).
    ///
    /// Reviving one of these features means deleting its name from here and
    /// routing it properly; `Phase8PreTests` fails if a name is in both this
    /// set and a routing list.
    nonisolated static let dormantTombstoneEntities: Set<String> = [
        "Initiative",
        "PrepChecklist",
        "PrepChecklistCompletion",
        "PrepChecklistItem",
        "TransitionChecklistItem",
        "TransitionPlan",
        "WorkCycleEntry",
        "WorkCycleSession",
        // Schema 23.
        "SequenceTrack",
        "StudentTrackEnrollment",
        "Track",
        "TrackStep"
    ]

    /// Entities whose features were removed but whose rows still exist: Apple
    /// Reminders sync, to-do subtasks and to-do templates, Classroom Jobs and
    /// their assignments, practice sessions (copied into check-ins by
    /// `PracticeCheckInCopy`) and note templates (2026-11, Simplify round two).
    ///
    /// Unlike the tombstones above they STAY in `privateEntityNames`. Taking a
    /// type with rows out of a store's configuration makes the next launch
    /// migrate its table away, destroying every row. So they keep their
    /// store and keep syncing, but have no Swift class (the model's class
    /// name is blank), aren't backed up, and are skipped when an old backup
    /// is restored (`BackupEntityTable.skippedOnImport`). No code fetches
    /// them by name except the launch step that clears their Apple Reminders
    /// links and the practice copy (`PracticeCheckInCopy`, `StudentDeletion`);
    /// `Phase8PreTests` checks that.
    nonisolated static let retiredEntities: Set<String> = [
        "ClassroomJob",
        "JobAssignment",
        "NoteTemplate",
        "PracticeSession",
        "Reminder",
        "TodoSubtask",
        "TodoTemplate"
    ]

    // MARK: - Entity Routing

    /// Assigns entities to Private/Shared configurations in the managed object model.
    ///
    /// Canonical NSPersistentCloudKitContainer sharing pattern: the classroom
    /// share's entities (`sharedEntityNames`: students, attendance, the school
    /// calendar and day locks) live in BOTH configurations so they can be
    /// routed to either store at runtime.
    ///
    /// - On the **lead-guide** device, new classroom records go to the
    ///   `.private`-scope private store (private.sqlite) — Core Data routes new
    ///   inserts to the first store that contains the entity, and we order
    ///   `persistentStoreDescriptions` as `[privateDesc, sharedDesc]`. The
    ///   lead-guide-owned classroom data must live in `.private` scope for
    ///   `container.share(_:to:)` to succeed; `.shared` scope is reserved for
    ///   data the user has accepted *from other users*.
    /// - On the **assistant** device, accepted classroom shares land in the
    ///   `.shared`-scope shared store (shared.sqlite) via
    ///   `container.acceptShareInvitations(into:)`. The same entity types are
    ///   available there too.
    ///
    /// Everything else (`privateEntityNames`: lessons, notes, work, …) is
    /// exclusive to the Private configuration.
    nonisolated private static func assignEntitiesToConfigurations(model: NSManagedObjectModel) {
        let allEntities = model.entities

        let sharedEntities = allEntities.filter { sharedEntityNames.contains($0.name ?? "") }
        let privateOnlyEntities = allEntities.filter { privateEntityNames.contains($0.name ?? "") }

        // Shared configuration: classroom entities only (receive-shares side).
        model.setEntities(sharedEntities, forConfigurationName: sharedConfiguration)

        // Private configuration: teacher-private + classroom entities. Classroom
        // entities appearing in both configs is what enables the canonical
        // two-store sharing pattern.
        let privateConfigEntities = privateOnlyEntities + sharedEntities
        model.setEntities(privateConfigEntities, forConfigurationName: privateConfiguration)

        let classroomCount = sharedEntities.count
        let privateExclusiveCount = privateOnlyEntities.count
        let privateConfigCount = privateConfigEntities.count
        let routingMsg = "Entity routing: \(privateConfigCount) in private " +
            "(\(privateExclusiveCount) exclusive + \(classroomCount) classroom), " +
            "\(classroomCount) in shared"
        logger.info("\(routingMsg, privacy: .public)")
    }

    /// Validates that all entity names in our routing tables exist in the model.
    /// Logs warnings for mismatches but does not crash — allows the app to continue.
    nonisolated private static func validateEntityRouting(model: NSManagedObjectModel) {
        let modelEntityNames = Set(model.entities.compactMap(\.name))
        let routedNames = sharedEntityNames.union(privateEntityNames)

        let missingFromModel = routedNames.subtracting(modelEntityNames)
        if !missingFromModel.isEmpty {
            logger.warning("Entity routing references entities not in model: \(missingFromModel)")
        }

        // Warn only about the unexpected. Warning about the known tombstones on
        // every launch trained everyone to scroll past the message, which is the
        // opposite of what a tripwire is for — and it reads as a data-loss
        // scare to anyone meeting it for the first time.
        let unrouted = modelEntityNames
            .subtracting(routedNames)
            .subtracting(dormantTombstoneEntities)
        if !unrouted.isEmpty {
            logger.warning("Model entities not assigned to any store: \(unrouted)")
        }

        let missingTombstones = dormantTombstoneEntities.subtracting(modelEntityNames)
        if !missingTombstones.isEmpty {
            logger.warning("Tombstone entities no longer in the model — prune the list: \(missingTombstones)")
        }
    }
}
