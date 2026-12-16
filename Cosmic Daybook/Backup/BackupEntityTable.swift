// BackupEntityTable.swift
// The one list of backed-up entity types.
//
// Everything that has to name every backed-up type reads this table: the
// collection step (`BackupService.entityCollectors`), the writer's serializers
// (`BackupWriter.entitySerializations`), the importer's decoders
// (`BackupImporter.entityDecoders`), the payload deduplicator and the entity
// registry that replace-mode restore clears. A type added here is collected,
// written, decoded, deduplicated and cleared together; before this table each
// of those kept its own list, and one that missed a type silently dropped its
// records on restore (ClassroomMembership in the deduplicator).
//
// Rows are in archive order, which `BackupStreamingExportTests` pins. The
// restore order is separate: each importer is different, so
// `BackupService.importRows` still calls them one by one (through
// `BackupRestoreRun`), asking for each type by its payload field.

import CoreData
import Foundation

/// A backup row type. Every DTO carries its record's `id`, which the payload
/// deduplicator keys on, and says when its record last changed, which a Merge
/// weighs against the record already here (`BackupRestoreRun.rows`).
nonisolated protocol BackupRowDTO: Codable, Sendable {
    var id: UUID { get }
    /// When the row's record last changed (`BackupMergeRule.changeDateAttribute`:
    /// its `modifiedAt`, or a note's `updatedAt`): nil for a type without one
    /// (a Merge then takes the backup's row, as it always has) or a row that
    /// lacks it (an older backup's, or a record that never had one).
    var rowModifiedAt: Date? { get }
    /// When the row's record was done, for a type a Merge judges by that
    /// (`BackupMergeRule.completionEntityNames`); nil for the rest, and for
    /// a row that isn't done.
    var rowCompletedAt: Date? { get }
}

nonisolated extension BackupRowDTO {
    var rowCompletedAt: Date? { nil }
}

/// One backed-up entity type and everything derived from it.
nonisolated struct BackupEntity: Sendable {
    /// The archive entity name ("Student", "WorkParticipantEntity", …).
    let name: String
    /// The `BackupPayload` array holding this type's rows. The restore asks
    /// for a type by this key path (`BackupRestoreRun.rows`), so a type can't
    /// be asked for under the wrong name.
    let field: PartialKeyPath<BackupPayload> & Sendable
    /// The Core Data class, for the registry and replace-mode clearing.
    let managedType: @Sendable () -> NSManagedObject.Type
    /// The first backup format that carries this type (0: every format the
    /// app reads). A Replace from an older one leaves it (`isCarried(by:)`).
    let firstFormat: Int
    /// Stored in one of the payload's always-present arrays: a type every
    /// notebook's backup holds, which a Replace won't run without
    /// (`BackupService.importRows`).
    let isRequired: Bool
    /// This type's rows in a payload, or nil when the payload has no entry
    /// for it (a later-format array left nil).
    let rowsIn: @Sendable (BackupPayload) -> [any BackupRowDTO]?
    let collector: BackupService.EntityCollector
    let serialization: BackupWriter.EntitySerialization
    let decoder: BackupImporter.EntityDecoder
    /// Keeps the first row of each `id` in this type's payload array, as a
    /// new array (the one-pass restore's deduplication, which left the
    /// original rows to its caller, so every type existed twice).
    let deduplicate: @Sendable (inout BackupPayload) -> Void
    /// Moves this type's rows from the first payload into the second, keeping
    /// the first row of each `id` — the same rows, in the same order, as
    /// `deduplicate` — in place: no second copy is made, and the first payload
    /// no longer holds them. How the restore reads a decoded payload one type
    /// at a time (`BackupPayloadSource`).
    let take: @Sendable (_ from: inout BackupPayload, _ into: inout BackupPayload) -> Void

    /// A type stored in one of the payload's always-present arrays.
    static func required<Object: NSManagedObject, DTO: BackupRowDTO>(
        _ name: String,
        _ type: Object.Type,
        _ field: WritableKeyPath<BackupPayload, [DTO]> & Sendable,
        _ transform: @escaping @MainActor ([Object]) -> [DTO],
        announcing announcement: BackupService.CollectionAnnouncement? = nil
    ) -> BackupEntity {
        BackupEntity(
            name: name,
            field: field,
            managedType: { Object.self },
            firstFormat: 0,
            isRequired: true,
            rowsIn: { $0[keyPath: field] },
            collector: .required(name, type, field, transform, announcing: announcement),
            serialization: BackupWriter.serialization(name) { $0[keyPath: field] },
            decoder: BackupImporter.rows(DTO.self, field),
            deduplicate: { $0[keyPath: field] = uniqueByID($0[keyPath: field]) },
            take: { from, into in
                var rows = from[keyPath: field]
                from[keyPath: field] = []
                removeRepeatedIDs(from: &rows)
                into[keyPath: field] = rows
            }
        )
    }

    /// A type stored in one of the payload's later-format (optional) arrays.
    /// `since`: the first format carrying it, if after v17 (the oldest read).
    static func optional<Object: NSManagedObject, DTO: BackupRowDTO>(
        _ name: String,
        _ type: Object.Type,
        _ field: WritableKeyPath<BackupPayload, [DTO]?> & Sendable,
        _ transform: @escaping @MainActor ([Object]) -> [DTO],
        since firstFormat: Int = 0,
        announcing announcement: BackupService.CollectionAnnouncement? = nil
    ) -> BackupEntity {
        BackupEntity(
            name: name,
            field: field,
            managedType: { Object.self },
            firstFormat: firstFormat,
            isRequired: false,
            rowsIn: { $0[keyPath: field] },
            collector: .optional(name, type, field, transform, announcing: announcement),
            serialization: BackupWriter.serialization(name) { $0[keyPath: field] ?? [] },
            decoder: BackupImporter.optionalRows(DTO.self, field),
            deduplicate: { $0[keyPath: field] = $0[keyPath: field].map(uniqueByID) },
            take: { from, into in
                // An absent type stays absent (nil), as the importers expect.
                guard var rows = from[keyPath: field] else { return }
                from[keyPath: field] = nil
                removeRepeatedIDs(from: &rows)
                into[keyPath: field] = rows
            }
        )
    }

    /// The rows in order, keeping the first of each `id`.
    static func uniqueByID<DTO: BackupRowDTO>(_ rows: [DTO]) -> [DTO] {
        var seen = Set<UUID>()
        return rows.filter { seen.insert($0.id).inserted }
    }

    /// `uniqueByID` in place: every row whose `id` an earlier row has is
    /// removed, and the rest keep their order. Rows with no repeated `id` —
    /// every well-formed backup — are not touched at all.
    static func removeRepeatedIDs<DTO: BackupRowDTO>(from rows: inout [DTO]) {
        var seen = Set<UUID>(minimumCapacity: rows.count)
        let repeated = rows.indices.filter { !seen.insert(rows[$0].id).inserted }
        guard !repeated.isEmpty else { return }
        rows.removeSubranges(RangeSet(repeated, within: rows))
    }
}

nonisolated enum BackupEntityTable {
    /// Every backed-up entity type, in archive order. Split into groups only to
    /// keep each array literal quick to type-check.
    static let entities: [BackupEntity] =
        coreEntities + workAndLessonEntities + templateEntities
            + organizationEntities + laterFormatEntities

    /// Every entity name, in archive order.
    static var names: [String] { entities.map(\.name) }

    /// Types older backups carry that are no longer written or restored: the
    /// types retired in Simplify round two (`CoreDataStack.retiredEntities`).
    /// A restore passes over their entries without a warning; the records
    /// already here stay.
    static var skippedOnImport: Set<String> { CoreDataStack.retiredEntities }

    /// Types an older backup carries that no store holds any more: their
    /// entries are skipped without a warning, since nothing here could hold
    /// them and the backup isn't from a newer version. The four came out at
    /// format 45 (schema 23, `docs/Plans/Plan - Retire the track entities.md`;
    /// they stay in the model only as dormant tombstones); what they held is
    /// read off the lessons and the presentation record now.
    static let retiredNames: Set<String> = ["Track", "TrackStep", "SequenceTrack", "StudentTrackEnrollment"]

    /// The type whose rows `field` holds, or nil for a payload array no
    /// backed-up type fills (the retired project types).
    static func entity(for field: AnyKeyPath) -> BackupEntity? {
        entities.first { ($0.field as AnyKeyPath) == field }
    }

    // MARK: - Groups

    private static let coreEntities: [BackupEntity] = [
        .required(
            "Student", CDStudent.self, \.students, StudentDTO.rows,
            announcing: .init(0.0, "Collecting students\u{2026}")
        ),
        .required(
            "Lesson", CDLesson.self, \.lessons, LessonDTO.rows,
            announcing: .init(0.06, "Collecting lessons\u{2026}")
        ),
        .required(
            "LessonAssignment", CDLessonAssignment.self, \.lessonAssignments, LessonAssignmentDTO.rows,
            announcing: .init(0.15, "Collecting lesson assignments\u{2026}")
        ),
        .required(
            "Note", CDNote.self, \.notes, NoteDTO.rows,
            announcing: .init(0.24, "Collecting notes\u{2026}")
        ),
        .required(
            "NonSchoolDay", CDNonSchoolDay.self, \.nonSchoolDays, NonSchoolDayDTO.rows,
            announcing: .init(0.27, "Collecting calendar data\u{2026}")
        ),
        .required("SchoolDayOverride", CDSchoolDayOverride.self, \.schoolDayOverrides, SchoolDayOverrideDTO.rows),
        .required(
            "StudentMeeting", CDStudentMeeting.self, \.studentMeetings, StudentMeetingDTO.rows,
            announcing: .init(0.30, "Collecting meetings\u{2026}")
        ),
        .required(
            "CommunityTopic", CDCommunityTopicEntity.self, \.communityTopics, CommunityTopicDTO.rows,
            announcing: .init(0.33, "Collecting community data\u{2026}")
        ),
        .required(
            "ProposedSolution", CDProposedSolutionEntity.self, \.proposedSolutions, ProposedSolutionDTO.rows
        ),
        .required(
            "CommunityAttachment", CDCommunityAttachment.self, \.communityAttachments, CommunityAttachmentDTO.rows
        ),
        .required(
            "AttendanceRecord", CDAttendanceRecord.self, \.attendance, AttendanceRecordDTO.rows,
            announcing: .init(0.36, "Collecting attendance and work completions\u{2026}")
        ),
        .required(
            "WorkCompletionRecord", CDWorkCompletionRecord.self, \.workCompletions, WorkCompletionRecordDTO.rows
        ),
        .required(
            "Project", CDProject.self, \.projects, ProjectDTO.rows,
            announcing: .init(0.39, "Collecting projects\u{2026}")
        ),
        .required("ProjectSession", CDProjectSession.self, \.projectSessions, ProjectSessionDTO.rows),
        .required("ProjectRole", CDProjectRole.self, \.projectRoles, ProjectRoleDTO.rows)
    ]

    private static let workAndLessonEntities: [BackupEntity] = [
        .optional(
            "WorkModel", CDWorkModel.self, \.workModels, WorkModelDTO.rows,
            announcing: .init(0.42, "Collecting work tracking\u{2026}")
        ),
        .optional("WorkCheckIn", CDWorkCheckIn.self, \.workCheckIns, WorkCheckInDTO.rows),
        .optional("WorkStep", CDWorkStep.self, \.workSteps, WorkStepDTO.rows),
        .optional(
            "WorkParticipantEntity", CDWorkParticipantEntity.self, \.workParticipants, WorkParticipantEntityDTO.rows
        ),
        .optional(
            "LessonAttachment", CDLessonAttachment.self, \.lessonAttachments, LessonAttachmentDTO.rows,
            announcing: .init(0.50, "Collecting lesson extras\u{2026}")
        ),
        .optional(
            "LessonPresentation", CDLessonPresentation.self, \.lessonPresentations, LessonPresentationDTO.rows
        ),
        // Joined during v19 (2026-06-25) without a bump, so v20 is the first
        // format whose every backup carries recall checks (bug hunt 2026-11-02, #10).
        .optional(
            "LessonRecallCheck", CDLessonRecallCheck.self, \.recallChecks, LessonRecallCheckDTO.rows, since: 20
        ),
        .optional("SampleWork", CDSampleWork.self, \.sampleWorks, SampleWorkDTO.rows),
        .optional("SampleWorkStep", CDSampleWorkStep.self, \.sampleWorkSteps, SampleWorkStepDTO.rows)
    ]

    private static let templateEntities: [BackupEntity] = [
        .optional(
            "MeetingTemplate", CDMeetingTemplate.self, \.meetingTemplates, MeetingTemplateDTO.rows,
            announcing: .init(0.55, "Collecting templates\u{2026}")
        ),
        .optional("CalendarEvent", CDCalendarEvent.self, \.calendarEvents, CalendarEventDTO.rows)
    ]

    private static let organizationEntities: [BackupEntity] = [
        .optional(
            "Document", CDDocument.self, \.documents, DocumentDTO.rows,
            announcing: .init(0.65, "Collecting supplies, schedules & issues\u{2026}")
        ),
        .optional("Supply", CDSupply.self, \.supplies, SupplyDTO.rows),
        .optional("Procedure", CDProcedure.self, \.procedures, ProcedureDTO.rows),
        .optional("Schedule", CDSchedule.self, \.schedules, ScheduleDTO.rows),
        .optional("ScheduleSlot", CDScheduleSlot.self, \.scheduleSlots, ScheduleSlotDTO.rows),
        .optional("Issue", CDIssue.self, \.issues, IssueDTO.rows),
        .optional("IssueAction", CDIssueAction.self, \.issueActions, IssueActionDTO.rows),
        .optional(
            "DevelopmentSnapshot", CDDevelopmentSnapshotEntity.self, \.developmentSnapshots,
            DevelopmentSnapshotDTO.rows,
            announcing: .init(0.75, "Collecting snapshots & to-dos\u{2026}")
        ),
        .optional("TodoItem", CDTodoItem.self, \.todoItems, TodoItemDTO.rows),
        .optional("TodayAgendaOrder", CDTodayAgendaOrder.self, \.todayAgendaOrders, TodayAgendaOrderDTO.rows),
        .optional(
            "PlanningRecommendation", CDPlanningRecommendation.self, \.planningRecommendations,
            PlanningRecommendationDTO.rows,
            announcing: .init(0.80, "Collecting recommendations & resources\u{2026}")
        ),
        .optional("Resource", CDResource.self, \.resources, ResourceDTO.rows),
        .optional("NoteStudentLink", CDNoteStudentLink.self, \.noteStudentLinks, NoteStudentLinkDTO.rows),
        .optional(
            "GoingOut", CDGoingOut.self, \.goingOuts, GoingOutDTO.rows,
            announcing: .init(0.85, "Collecting going-outs & transitions\u{2026}")
        ),
        .optional(
            "GoingOutChecklistItem", CDGoingOutChecklistItem.self, \.goingOutChecklistItems,
            GoingOutChecklistItemDTO.rows
        ),
        .optional(
            "CalendarNote", CDCalendarNote.self, \.calendarNotes, CalendarNoteDTO.rows,
            announcing: .init(0.90, "Collecting calendar notes & meetings\u{2026}")
        ),
        .optional("ScheduledMeeting", CDScheduledMeeting.self, \.scheduledMeetings, ScheduledMeetingDTO.rows),
        .optional(
            "ClassroomMembership", CDClassroomMembership.self, \.classroomMemberships, ClassroomMembershipDTO.rows,
            announcing: .init(0.93, "Collecting classroom memberships\u{2026}")
        ),
        .optional(
            "MeetingWorkReview", CDMeetingWorkReview.self, \.meetingWorkReviews, MeetingWorkReviewDTO.rows,
            announcing: .init(0.95, "Collecting meeting work reviews & focus items\u{2026}")
        ),
        .optional("StudentFocusItem", CDStudentFocusItem.self, \.studentFocusItems, StudentFocusItemDTO.rows)
    ]

    /// Format v18 (stories, book club, year plan, day pads), v20 (guardians,
    /// parent communications), v21 (teaching-album annotations), v27 (orders),
    /// v30 (attendance day locks), v31 (supply transactions), v34 (front-desk
    /// emails and their settings), v38 (the names people set for themselves),
    /// v42 (Schedules), v47 (each child's level history) and v48 (strands,
    /// each child's current Up next strands, and lessons' parsha
    /// connections), each with the format it joined (`since`). Locked
    /// days say v23: from then until v30 a backup carried them as
    /// `Attendance.locked.<date>` settings, which a restore turns into lock
    /// records (`AttendanceDayLocks.carryOverRestoredLocks`).
    private static let laterFormatEntities: [BackupEntity] = [
        .optional(
            "DayPad", CDDayPad.self, \.dayPads, DayPadDTO.rows, since: 18,
            announcing: .init(0.97, "Collecting stories, book club & year plan\u{2026}")
        ),
        .optional("YearPlanEntry", CDYearPlanEntry.self, \.yearPlanEntries, YearPlanEntryDTO.rows, since: 18),
        .optional(
            "LessonSequenceSettings", CDLessonSequenceSettings.self, \.lessonSequenceSettings,
            LessonSequenceSettingsDTO.rows, since: 18
        ),
        .optional("Story", CDStory.self, \.stories, StoryDTO.rows, since: 18),
        .optional("BookClubPacket", CDBookClubPacket.self, \.bookClubPackets, BookClubPacketDTO.rows, since: 18),
        .optional("BookClubSession", CDBookClubSession.self, \.bookClubSessions, BookClubSessionDTO.rows, since: 18),
        .optional("BookClubMeeting", CDBookClubMeeting.self, \.bookClubMeetings, BookClubMeetingDTO.rows, since: 18),
        .optional(
            "Guardian", CDGuardian.self, \.guardians, GuardianDTO.rows, since: 20,
            announcing: .init(0.98, "Collecting guardians & parent communications\u{2026}")
        ),
        .optional(
            "ParentCommunication", CDParentCommunication.self, \.parentCommunications, ParentCommunicationDTO.rows,
            since: 20
        ),
        .optional(
            "AlbumBookmark", CDAlbumBookmark.self, \.albumBookmarks, AlbumBookmarkDTO.rows, since: 21,
            announcing: .init(0.99, "Collecting album bookmarks & notes\u{2026}")
        ),
        .optional("AlbumPageNote", CDAlbumPageNote.self, \.albumPageNotes, AlbumPageNoteDTO.rows, since: 21),
        .optional(
            "AlbumRecentVisit", CDAlbumRecentVisit.self, \.albumRecentVisits, AlbumRecentVisitDTO.rows, since: 21
        ),
        .optional(
            "AlbumReadingPosition", CDAlbumReadingPosition.self, \.albumReadingPositions, AlbumReadingPositionDTO.rows,
            since: 21
        ),
        .optional("AlbumHighlight", CDAlbumHighlight.self, \.albumHighlights, AlbumHighlightDTO.rows, since: 21),
        .optional("AlbumPageInk", CDAlbumPageInk.self, \.albumPageInk, AlbumPageInkDTO.rows, since: 21),
        .optional("OrderItem", CDOrderItem.self, \.orderItems, OrderItemDTO.rows, since: 27),
        .optional(
            "AttendanceDayLock", CDAttendanceDayLock.self, \.attendanceDayLocks, AttendanceDayLockDTO.rows, since: 23
        ),
        .optional(
            "SupplyTransaction", CDSupplyTransaction.self, \.supplyTransactions, SupplyTransactionDTO.rows, since: 31
        ),
        .optional(
            "AttendanceEmailSend", CDAttendanceEmailSend.self, \.attendanceEmailSends, AttendanceEmailSendDTO.rows,
            since: 34
        ),
        .optional(
            "AttendanceEmailSettings", CDAttendanceEmailSettings.self, \.attendanceEmailSettings,
            AttendanceEmailSettingsDTO.rows, since: 34
        ),
        .optional("ClassroomPerson", CDClassroomPerson.self, \.classroomPeople, ClassroomPersonDTO.rows, since: 38),
        .optional("TimetableLane", CDTimetableLane.self, \.timetableLanes, TimetableLaneDTO.rows, since: 42),
        .optional("TimetableBlock", CDTimetableBlock.self, \.timetableBlocks, TimetableBlockDTO.rows, since: 42),
        .optional("TimetableChange", CDTimetableChange.self, \.timetableChanges, TimetableChangeDTO.rows, since: 42),
        .optional(
            "TimetableBooking", CDTimetableBooking.self, \.timetableBookings, TimetableBookingDTO.rows, since: 42
        ),
        .optional("LevelChange", CDLevelChange.self, \.levelChanges, LevelChangeDTO.rows, since: 47),
        .optional("Strand", CDStrand.self, \.strands, StrandDTO.rows, since: 48),
        .optional("StrandPick", CDStrandPick.self, \.strandPicks, StrandPickDTO.rows, since: 48),
        .optional(
            "ParshaConnection", CDParshaConnection.self, \.parshaConnections, ParshaConnectionDTO.rows, since: 48
        ),
        .optional("UpNextMark", CDUpNextMark.self, \.upNextMarks, UpNextMarkDTO.rows, since: 49)
    ]
}
