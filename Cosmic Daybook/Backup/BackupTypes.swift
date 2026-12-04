import Foundation

// MARK: - Constants
nonisolated public enum BackupFile: Sendable {
    /// Marked as nonisolated to allow access from Sendable contexts (e.g., FileDocument static properties)
    nonisolated public static let fileExtension = "mtbbackup"
}

// MARK: - PreferencesDTO and PreferenceValueDTO
nonisolated public struct PreferencesDTO: Codable, Sendable {
    public var values: [String: PreferenceValueDTO]
}

nonisolated public enum PreferenceValueDTO: Codable, Sendable, Equatable {
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case data(Data)
    case date(Date)
    /// A property-list array or dictionary (binary plist bytes). Carries the
    /// few list/map preferences — todo tag order, album folder bookmarks, the
    /// album fingerprint map — that the scalar cases can't.
    case plist(Data)

    enum CodingKeys: String, CodingKey {
        case type
        case value
    }

    enum ValueType: String, Codable {
        case bool
        case int
        case double
        case string
        case data
        case date
        case plist
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(ValueType.self, forKey: .type)
        switch type {
        case .bool:
            self = .bool(try container.decode(Bool.self, forKey: .value))
        case .int:
            self = .int(try container.decode(Int.self, forKey: .value))
        case .double:
            self = .double(try container.decode(Double.self, forKey: .value))
        case .string:
            self = .string(try container.decode(String.self, forKey: .value))
        case .data:
            self = .data(try container.decode(Data.self, forKey: .value))
        case .date:
            self = .date(try container.decode(Date.self, forKey: .value))
        case .plist:
            self = .plist(try container.decode(Data.self, forKey: .value))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .bool(let b):
            try container.encode(ValueType.bool, forKey: .type)
            try container.encode(b, forKey: .value)
        case .int(let i):
            try container.encode(ValueType.int, forKey: .type)
            try container.encode(i, forKey: .value)
        case .double(let d):
            try container.encode(ValueType.double, forKey: .type)
            try container.encode(d, forKey: .value)
        case .string(let s):
            try container.encode(ValueType.string, forKey: .type)
            try container.encode(s, forKey: .value)
        case .data(let data):
            try container.encode(ValueType.data, forKey: .type)
            try container.encode(data, forKey: .value)
        case .date(let date):
            try container.encode(ValueType.date, forKey: .type)
            try container.encode(date, forKey: .value)
        case .plist(let data):
            try container.encode(ValueType.plist, forKey: .type)
            try container.encode(data, forKey: .value)
        }
    }
}

// MARK: - BackupPayload
nonisolated public struct BackupPayload: Codable, Sendable {

    enum CodingKeys: String, CodingKey {
        case items, students, lessons
        case lessonAssignments, notes, nonSchoolDays, schoolDayOverrides
        case studentMeetings, communityTopics, proposedSolutions, communityAttachments
        case attendance, workCompletions
        case projects, projectAssignmentTemplates, projectSessions, projectRoles
        case projectTemplateWeeks, projectWeekRoleAssignments
        case workModels
        case workCheckIns, workSteps, workParticipants
        case lessonAttachments, lessonPresentations, recallChecks
        case sampleWorks, sampleWorkSteps
        case meetingTemplates
        case calendarEvents
        case documents
        case supplies, procedures
        case schedules, scheduleSlots
        case issues, issueActions
        case developmentSnapshots
        case todoItems
        case todayAgendaOrders
        case planningRecommendations, resources, noteStudentLinks
        case goingOuts, goingOutChecklistItems
        case calendarNotes, scheduledMeetings
        case classroomMemberships
        case meetingWorkReviews, studentFocusItems
        case dayPads, yearPlanEntries, lessonSequenceSettings
        case stories, bookClubPackets, bookClubSessions, bookClubMeetings
        case guardians, parentCommunications
        case albumBookmarks, albumPageNotes, albumRecentVisits
        case albumReadingPositions, albumHighlights, albumPageInk
        case orderItems
        case attendanceDayLocks
        case supplyTransactions
        case attendanceEmailSends
        case attendanceEmailSettings
        case classroomPeople
        case timetableLanes, timetableBlocks, timetableChanges, timetableBookings
        case levelChanges
        case strands, strandPicks, parshaConnections
        case upNextMarks
        case preferences
    }

    // Arrays for each entity type as DTOs (IDs only for relationships; exclude file bytes)
    public var items: [ItemDTO]
    public var students: [StudentDTO]
    public var lessons: [LessonDTO]
    public var lessonAssignments: [LessonAssignmentDTO]
    public var notes: [NoteDTO]
    public var nonSchoolDays: [NonSchoolDayDTO]
    public var schoolDayOverrides: [SchoolDayOverrideDTO]
    public var studentMeetings: [StudentMeetingDTO]
    public var communityTopics: [CommunityTopicDTO]
    public var proposedSolutions: [ProposedSolutionDTO]
    public var communityAttachments: [CommunityAttachmentDTO]

    // Attendance and Work Completions
    public var attendance: [AttendanceRecordDTO]
    public var workCompletions: [WorkCompletionRecordDTO]

    // CDProject entities
    public var projects: [ProjectDTO]
    public var projectAssignmentTemplates: [ProjectAssignmentTemplateDTO]
    public var projectSessions: [ProjectSessionDTO]
    public var projectRoles: [ProjectRoleDTO]
    public var projectTemplateWeeks: [ProjectTemplateWeekDTO]
    public var projectWeekRoleAssignments: [ProjectWeekRoleAssignmentDTO]

    // Work models (format v11+) — the parent entity for work tracking
    public var workModels: [WorkModelDTO]?

    // Work tracking (format v8+)
    public var workCheckIns: [WorkCheckInDTO]?
    public var workSteps: [WorkStepDTO]?
    public var workParticipants: [WorkParticipantEntityDTO]?

    // CDLesson extras (format v8+)
    public var lessonAttachments: [LessonAttachmentDTO]?
    public var lessonPresentations: [LessonPresentationDTO]?
    // Lesson recall / retention checks
    public var recallChecks: [LessonRecallCheckDTO]?
    // Sample works (format v10+)
    public var sampleWorks: [SampleWorkDTO]?
    public var sampleWorkSteps: [SampleWorkStepDTO]?

    // Templates (format v8+)
    public var meetingTemplates: [MeetingTemplateDTO]?

    // Calendar (format v8+)
    public var calendarEvents: [CalendarEventDTO]?

    // Documents metadata (format v8+)
    public var documents: [DocumentDTO]?

    // Supplies & Procedures (format v8+)
    public var supplies: [SupplyDTO]?
    public var procedures: [ProcedureDTO]?

    // Schedules (format v8+)
    public var schedules: [ScheduleDTO]?
    public var scheduleSlots: [ScheduleSlotDTO]?

    // Issues (format v8+)
    public var issues: [IssueDTO]?
    public var issueActions: [IssueActionDTO]?

    // Development (format v8+)
    public var developmentSnapshots: [DevelopmentSnapshotDTO]?

    // Todos (format v8+)
    public var todoItems: [TodoItemDTO]?

    // Agenda ordering (format v8+)
    public var todayAgendaOrders: [TodayAgendaOrderDTO]?

    // Planning recommendations (format v11+)
    public var planningRecommendations: [PlanningRecommendationDTO]?

    // Resources (format v11+)
    public var resources: [ResourceDTO]?

    // CDNote-CDStudent junction links (format v11+)
    public var noteStudentLinks: [NoteStudentLinkDTO]?

    // Going Out (format v12+)
    public var goingOuts: [GoingOutDTO]?
    public var goingOutChecklistItems: [GoingOutChecklistItemDTO]?

    // Calendar Notes (format v12+)
    public var calendarNotes: [CalendarNoteDTO]?

    // Scheduled Meetings (format v12+)
    public var scheduledMeetings: [ScheduledMeetingDTO]?

    // Classroom Membership (format v13+)
    public var classroomMemberships: [ClassroomMembershipDTO]?

    // Meeting-Work Integration (format v14+)
    public var meetingWorkReviews: [MeetingWorkReviewDTO]?
    public var studentFocusItems: [StudentFocusItemDTO]?

    // Stories, Book Club, Year Plan, Day Pads (format v18+)
    public var dayPads: [DayPadDTO]?
    public var yearPlanEntries: [YearPlanEntryDTO]?
    public var lessonSequenceSettings: [LessonSequenceSettingsDTO]?
    public var stories: [StoryDTO]?
    public var bookClubPackets: [BookClubPacketDTO]?
    public var bookClubSessions: [BookClubSessionDTO]?
    public var bookClubMeetings: [BookClubMeetingDTO]?

    // Guardians & Parent Communications (format v20+)
    public var guardians: [GuardianDTO]?
    public var parentCommunications: [ParentCommunicationDTO]?

    // Teaching-album annotations (format v21+)
    public var albumBookmarks: [AlbumBookmarkDTO]?
    public var albumPageNotes: [AlbumPageNoteDTO]?
    public var albumRecentVisits: [AlbumRecentVisitDTO]?
    public var albumReadingPositions: [AlbumReadingPositionDTO]?
    public var albumHighlights: [AlbumHighlightDTO]?
    public var albumPageInk: [AlbumPageInkDTO]?

    // Orders (format v27+)
    public var orderItems: [OrderItemDTO]?

    // Locked attendance days (format v30+). Older backups carry locks as
    // `Attendance.locked.<date>` preferences instead; restore converts them.
    public var attendanceDayLocks: [AttendanceDayLockDTO]?

    // Supply stock changes (format v31+). Older backups left them out, so a
    // restore from one keeps each supply's quantity but none of its history.
    public var supplyTransactions: [SupplyTransactionDTO]?

    // Front-desk attendance emails sent, and the guide's settings for them as
    // the classroom share carries them (format v34+, schema 12).
    public var attendanceEmailSends: [AttendanceEmailSendDTO]?
    public var attendanceEmailSettings: [AttendanceEmailSettingsDTO]?

    // The names people in the classroom set for themselves (format v38+,
    // schema 16), one row per person, as the classroom share carries them.
    public var classroomPeople: [ClassroomPersonDTO]?

    // Schedules (format v42+, schema 20): the lanes, their blocks, one day's
    // changes, and the bookings that tell the Assistant who is with the guide.
    public var timetableLanes: [TimetableLaneDTO]?
    public var timetableBlocks: [TimetableBlockDTO]?
    public var timetableChanges: [TimetableChangeDTO]?
    public var timetableBookings: [TimetableBookingDTO]?

    // Each child's level history (format v47+, schema 25), the guide's own.
    public var levelChanges: [LevelChangeDTO]?

    // The library's strands, each child's current Up next strands and each
    // lesson's parsha connections (format v48+, schema 26), the guide's own.
    public var strands: [StrandDTO]?
    public var strandPicks: [StrandPickDTO]?
    public var parshaConnections: [ParshaConnectionDTO]?

    // Up next's marks (format v49+, schema 27), the guide's own.
    public var upNextMarks: [UpNextMarkDTO]?

    // Lightweight app/user metadata (preferences) as typed dictionary
    public var preferences: PreferencesDTO
}

// MARK: - BackupEnvelope

/// The file-level facts about a backup being restored — everything the
/// resulting `BackupOperationSummary` reports that isn't derived from the
/// payload itself. Grouped so a restore's source (`BackupRestoreSource`)
/// carries one value instead of five parallel `envelope*` fields.
///
/// `Sendable` because the decode half of the import pipeline
/// (`BackupImporter.decodeArchive`) runs off the main actor, so these values
/// cross an isolation boundary on their way to the main-actor import.
nonisolated public struct BackupEnvelope: Sendable {
    public let formatVersion: Int
    public let encrypted: Bool
    public let createdAt: Date
    public let fileName: String
    public let entityCounts: [String: Int]

    public init(
        formatVersion: Int,
        encrypted: Bool,
        createdAt: Date,
        fileName: String,
        entityCounts: [String: Int]
    ) {
        self.formatVersion = formatVersion
        self.encrypted = encrypted
        self.createdAt = createdAt
        self.fileName = fileName
        self.entityCounts = entityCounts
    }
}

// MARK: - BackupOperationSummary
nonisolated public struct BackupOperationSummary: Identifiable, Sendable {
    public enum Kind: Sendable, Equatable {
        case export
        case `import`
    }

    public let id = UUID()
    public let kind: Kind
    public let fileName: String
    public let formatVersion: Int
    public let encryptUsed: Bool
    public let createdAt: Date
    public let entityCounts: [String: Int]
    public let warnings: [String]
    /// Information for the guide that isn't a warning ("Includes 12 note photos…").
    public var notes: [String] = []

    /// Copy with extra warnings appended — used to surface decode-time skips
    /// in the summary the UI shows after an import.
    public func appending(warnings extra: [String]) -> BackupOperationSummary {
        BackupOperationSummary(
            kind: kind,
            fileName: fileName,
            formatVersion: formatVersion,
            encryptUsed: encryptUsed,
            createdAt: createdAt,
            entityCounts: entityCounts,
            warnings: warnings + extra,
            notes: notes
        )
    }
}

// MARK: - RestorePreview (for Restore Preview UI)
nonisolated public struct RestorePreview: Codable, Sendable, Equatable {
    public var mode: String
    public var entityInserts: [String: Int]
    /// Records already here that the restore brings to the backup's version.
    public var entitySkips: [String: Int]
    public var entityDeletes: [String: Int]
    /// Records already here that the restore leaves as they are: changed
    /// here since the backup, or a to-do done since (a Merge's newer wins,
    /// `BackupMergeRule`; bug hunt 2026-11-02, #1).
    public var entityKept: [String: Int]
    public var totalInserts: Int
    public var totalDeletes: Int
    public var warnings: [String]
    /// When the backup was made (its manifest's time); nil where a preview
    /// was made without one.
    public var backupCreatedAt: Date?
    public init(
        mode: String,
        entityInserts: [String: Int], entitySkips: [String: Int],
        entityDeletes: [String: Int],
        entityKept: [String: Int] = [:],
        totalInserts: Int, totalDeletes: Int,
        warnings: [String],
        backupCreatedAt: Date? = nil
    ) {
        self.mode = mode
        self.entityInserts = entityInserts
        self.entitySkips = entitySkips
        self.entityDeletes = entityDeletes
        self.entityKept = entityKept
        self.totalInserts = totalInserts
        self.totalDeletes = totalDeletes
        self.warnings = warnings
        self.backupCreatedAt = backupCreatedAt
    }

    /// How many records the restore leaves as they are.
    public var totalKept: Int { entityKept.values.reduce(0, +) }
}
