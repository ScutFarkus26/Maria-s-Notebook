import Foundation

/// Centralized UserDefaults keys to prevent typos and improve maintainability.
/// All keys should be defined here and referenced via this enum.
nonisolated enum UserDefaultsKeys {
    // Keys written through `CloudKitEnvironment.scoped` describe one CloudKit
    // environment's notebook — its history positions, first download, sync
    // log, user record name — so the Development and Production copies on one
    // device never read each other's. Development keeps the bare key.

    // MARK: - App Core
    static let useInMemoryStoreOnce = "UseInMemoryStoreOnce"
    static let ephemeralSessionFlag = "SwiftDataEphemeralSession"
    static let lastStoreErrorDescription = "SwiftDataLastErrorDescription"
    /// True while this session runs on an in-memory store (the notebook
    /// couldn't be opened, or a DEBUG "use in-memory store" run): nothing
    /// saves. Set wherever the in-memory fallback is chosen; the safe-mode
    /// banner reads it instead of searching `lastStoreErrorDescription`.
    static let inMemoryStoreSession = "Store.inMemorySession"
    static let enableCloudKitSync = "EnableCloudKitSync"
    /// Set when the database-error screen restored a backup with iCloud
    /// sync off (`RestoredWithSyncOff`): turning sync on asks first, since the
    /// restored notebook uploads beside the copy already in iCloud. Cleared
    /// on Turn On Anyway. Device-local; never backed up.
    static let restoredWithSyncOff = "Sync.restoredWithSyncOff"
    static let cloudKitActive = "CloudKitActive"
    static let cloudKitLastErrorDescription = "CloudKitLastErrorDescription"
    static var cloudKitLastSuccessfulSyncDate: String {
        CloudKitEnvironment.scoped("CloudKitSync.lastSuccessfulSyncDate")
    }
    /// The plain-English sync error shown in Settings.
    static var cloudKitLastSyncError: String { CloudKitEnvironment.scoped("CloudKitSync.lastSyncError") }
    /// The raw text behind `cloudKitLastSyncError`, for the Details disclosure and `sync_status`.
    static var cloudKitLastSyncErrorDetail: String { CloudKitEnvironment.scoped("CloudKitSync.lastSyncErrorDetail") }
    /// What kind of problem `cloudKitLastSyncError` is (`CloudKitSyncStatusService.SyncErrorKind`),
    /// so coming back online or signing in clears the right one.
    static var cloudKitLastSyncErrorKind: String { CloudKitEnvironment.scoped("CloudKitSync.lastSyncErrorKind") }
    static var cloudKitErrorLog: String { CloudKitEnvironment.scoped("cloudKitErrorLog") }
    /// The history processor's position in each store: archived
    /// `NSPersistentHistoryToken` data keyed by `NSPersistentStore.identifier`.
    static var persistentHistoryStoreTokens: String { CloudKitEnvironment.scoped("PersistentHistory.storeTokens") }
    static var persistentHistoryLastPurgeDate: String { CloudKitEnvironment.scoped("PersistentHistory.lastPurgeDate") }
    static var cloudKitLastSuccessfulExportStartDate: String {
        CloudKitEnvironment.scoped("CloudKitSync.lastSuccessfulExportStartDate")
    }

    // MARK: - Planning
    static let planningRootViewMode = "PlanningRootView.mode"
    static let planningInboxOrder = "PlanningInbox.order"
    
    // MARK: - Backup
    static let lastBackupTimeInterval = "lastBackupTimeInterval"

    // MARK: - Auto Backup
    static let autoBackupEnabled = "AutoBackup.enabled"
    static let autoBackupRetentionCount = "AutoBackup.retentionCount"
    static let autoBackupScheduledEnabled = "AutoBackup.scheduledEnabled"
    static let autoBackupIntervalHours = "AutoBackup.intervalHours"
    /// `timeIntervalSinceReferenceDate` of the last scheduled auto-backup run.
    static let autoBackupLastScheduledDate = "AutoBackup.lastScheduledDate"
    static let autoBackupLastBackgroundDate = "AutoBackup.lastBackgroundDate"
    /// Whether backups carry the note photos (format v28). Default on.
    static let backupIncludesNotePhotos = "Backup.includesNotePhotos"

    // MARK: - Attendance
    // Dynamic keys: "Attendance.locked.<yyyy-MM-dd>"
    /// The Attendance screen's view on the Mac and iPad: the roll, or the
    /// list of every mark (`AttendanceScreenView`).
    static let attendanceScreenView = "Attendance.screenView"
    
    // MARK: - CDLesson Age
    static let lessonAgeWarningDays = "LessonAge.warningDays"
    static let lessonAgeOverdueDays = "LessonAge.overdueDays"
    static let lessonAgeFreshColorHex = "LessonAge.freshColorHex"
    static let lessonAgeWarningColorHex = "LessonAge.warningColorHex"
    static let lessonAgeOverdueColorHex = "LessonAge.overdueColorHex"
    
    // MARK: - Work Age
    static let workAgeWarningDays = "WorkAge.warningDays"
    static let workAgeOverdueDays = "WorkAge.overdueDays"
    static let workAgeFreshColorHex = "WorkAge.freshColorHex"
    static let workAgeWarningColorHex = "WorkAge.warningColorHex"
    static let workAgeOverdueColorHex = "WorkAge.overdueColorHex"
    
    // MARK: - General
    // The retired test-student setting (removed 2026-12-03); kept because
    // settings backups list these keys.
    static let generalShowTestStudents = "General.showTestStudents"
    static let generalTestStudentNames = "General.testStudentNames"
    
    // MARK: - Debug
    static let debugSimulateDatabaseInitFailure = "DEBUG_SimulateDatabaseInitFailure"
    
    // MARK: - Todos
    static let todoTagOrder = "Todo.tagOrder"
    static let todoHideCompleted = "Todo.hideCompleted"

    // MARK: - AI
    /// Off by default: the app's AI must not move student records from the
    /// device to Private Cloud Compute without an explicit school choice.
    static let aiAllowAutomaticPrivateCloud = "AI.allowAutomaticPrivateCloud"
    /// Off by default: exposing notebook data to MCP clients (Claude
    /// Desktop) is an explicit teacher choice. macOS only.
    static let aiMCPServerEnabled = "AI.mcpServerEnabled"
    /// Security-scoped bookmarks ([Data]) of the folders Claude Desktop may
    /// attach lesson files from (Settings › Claude Desktop). macOS only; kept
    /// on this Mac (a bookmark opens only on the Mac that made it), so never
    /// synced or moved to another device, but backed up.
    static let aiMCPAttachFolderBookmarks = "AI.mcpAttachFolderBookmarks"

    // MARK: - Parent Reports

    static let parentReportsReminderEnabled = "ParentReports.reminderEnabled"

    // MARK: - CDLesson Planning
    // The retired AI lesson planner's settings (plan "Library essentials", Step 4).
    // Nothing reads them now; they stay so backups and the settings export carry
    // them as before.
    static let lessonPlanningTimeout = "LessonPlanning.timeout"
    static let lessonPlanningSystemPrompt = "LessonPlanning.systemPrompt"
    static let lessonPlanningDefaultDepth = "LessonPlanning.defaultDepth"
    static let lessonPlanningTemperature = "LessonPlanning.temperature"

    // MARK: - Presentations
    static let presentationHistoryNameDisplayStyle = "PresentationHistory.nameDisplayStyle"
    static let lessonsAgendaMissWindow = "LessonsAgenda.missWindow"
    static let planningRecentWindowDays = "Planning.recentWindowDays"
    /// What the merged calendar shows: a `CalendarKindFilter` raw value.
    static let calendarVisibleKinds = "Calendar.visibleKinds"

    // MARK: - Quick CDNote Button
    static let quickNoteButtonOffsetX = "QuickNoteButton.offsetX"
    static let quickNoteButtonOffsetY = "QuickNoteButton.offsetY"
    static let quickCaptureButtonVisible = "QuickCaptureButton.visible"

    // MARK: - Lessons
    /// Which spine the Lessons map is grouped by (a `MapSpine` raw value).
    static let lessonsMapSpine = "Lessons.mapSpine"

    // MARK: - Students
    static let studentDetailViewActiveTab = "StudentDetailView.activeTab"
    static let meetingsWorkflowDaysSinceThreshold = "MeetingsWorkflow.daysSinceThreshold"
    static let meetingsWorkflowRequeuedStudents = "MeetingsWorkflow.requeuedStudents"
    /// The Meetings screen's view: the queue, or every meeting's history
    /// (`MeetingsScreenView`).
    static let meetingsScreenView = "MeetingsWorkflow.screenView"
    static let studentsViewSortOrder = "StudentsView.sortOrder"
    static let studentsViewSelectedFilter = "StudentsView.selectedFilter"
    static let studentPickerSortOrder = "StudentPicker.sortOrder"

    // MARK: - Onboarding
    static let hasCompletedOnboarding = "hasCompletedOnboarding"

    // MARK: - Settings
    /// Last-opened settings category (a `SettingsCategory` raw value).
    static let settingsSelectedCategory = "settings_selectedCategory"
    /// Version whose "What's New" banner the guide has already dismissed.
    /// Id of the newest What's New release (`WhatsNewBanner.releaseID`) the guide has hidden.
    static let whatsNewDismissedRelease = "WhatsNew.dismissedRelease"

    // MARK: - Planning Calendar
    static let planningCalendarShowTodos = "PlanningCalendar.showTodos"
    static let planningCalendarShowParsha = "PlanningCalendar.showParsha"
    static let planningCalendarShowNotes = "PlanningCalendar.showNotes"
    static let planningCalendarShowHolidays = "PlanningCalendar.showHolidays"
    static let planningCalendarShowEvents = "PlanningCalendar.showEvents"

    // MARK: - Calendar Sync
    static let calendarSyncIdentifiers = "CalendarSync.syncCalendarIdentifiers"
    static let calendarSyncNames = "CalendarSync.syncCalendarNames"

    // MARK: - Checklist
    static let checklistSelectedArea = "Checklist.selectedArea"

    // MARK: - Work
    static let workAgendaHideScheduled = "WorkAgenda.hideScheduled"
    static let workAgendaVisibleKinds = "WorkAgenda.visibleKinds"
    /// Whether the Scheduled calendar pane is open beneath the list it is
    /// scheduled from. Collapsing it hands the whole screen back to the list.
    static let workAgendaCalendarExpanded = "WorkAgenda.calendarExpanded"
    /// The calendar pane's share of the workspace height, 0.2–0.7.
    static let workAgendaCalendarFraction = "WorkAgenda.calendarFraction"

    // MARK: - Migrations
    static let retiredAIKeysRemovedV1 = "Migration.retiredAIKeysRemoved.v1"

    // MARK: - Classroom Sharing
    static var classroomIdentityRecordName: String { CloudKitEnvironment.scoped("ClassroomIdentity.userRecordName") }
    static let classroomIdentityDisplayName = "ClassroomIdentity.displayName"
    /// Set once this device has carried its old `Attendance.locked.<date>`
    /// settings into `AttendanceDayLock` records (per CloudKit environment).
    static var attendanceLocksCarriedOver: String {
        CloudKitEnvironment.scoped("Attendance.locksCarriedOver")
    }
    /// Set once this device has given levels to the staples kept as counts
    /// before schema 15 (`RestockLevelBackfill`), per CloudKit environment.
    static var restockLevelsFromCounts: String {
        CloudKitEnvironment.scoped("Migration.restockLevelsFromCounts.v1")
    }
    /// URIs of classroom records this device created before the classroom
    /// share's pin arrived, waiting to be attached (`SharedStoreOrphanGuard`).
    /// Device-local; never exported.
    static var classroomSharePendingAttach: String {
        CloudKitEnvironment.scoped("ClassroomShare.pendingAttach")
    }
    /// Set while a fresh private store is still receiving its first download
    /// from iCloud (see `FirstDownloadGate`). Device-local; never exported.
    static var firstDownloadPending: String { CloudKitEnvironment.scoped("CloudKit.firstDownloadPending") }

    /// One-shot flag the user sets via Settings → Database → "Reset Local
    /// Cache". On the next launch, `CoreDataStack.init` checks this flag,
    /// deletes the on-disk stores (along with their WAL/SHM siblings and
    /// related migration/sharing flags), then clears it. The container then
    /// reconstitutes from CloudKit. Used to recover from corrupt persistent
    /// history that prevents `NSCloudKitMirroringDelegate` from initializing.
    /// Per store environment: a Development build must never carry out a
    /// Production notebook's reset, or the other way round.
    static var resetLocalCacheOnLaunch: String { CloudKitEnvironment.scoped("AppCore.resetLocalCacheOnLaunch") }

    /// Set after the first launch-time check-in link repair on this device.
    /// Orphaned check-ins are only deleted from the second run on, so a fresh
    /// install still importing its work rows from CloudKit deletes nothing.
    static var checkInLinkRepairHasRun: String { CloudKitEnvironment.scoped("DataMigrations.checkInLinkRepair.hasRun") }
    /// Student ids the launch cleanups found missing, with when each was first seen missing
    /// (`OrphanStudentGrace`). Per store environment; cleared by Reset Local Cache.
    static var orphanStudentGrace: String { CloudKitEnvironment.scoped("DataMigrations.orphanStudentGrace") }
    static let resetLocalCacheArmedAt = "AppCore.resetLocalCacheArmedAt"
    static let resetLocalCacheArmedSource = "AppCore.resetLocalCacheArmedSource"

    // MARK: - Today
    static let todayDayPadExpanded = "Today.dayPadExpanded"
    static let todayDoneTodayExpanded = "Today.doneTodayExpanded"
    /// Which Also today lines are open: "whosNext,todosAndRest" (`TodayAlsoToday`).
    static let todayAlsoTodayOpen = "Today.alsoTodayOpen"
    /// Per-date key for Teaching / Wrap-up picked by hand: "Today.wrapUpChoice.<yyyy-MM-dd>"
    /// (`TodayWrapUp`); this device only, for that day.
    static let todayWrapUpChoicePrefix = "Today.wrapUpChoice."
    /// Dynamic per-date keys for dismissable Today cards: "Today.dayCardDismissed.<yyyy-MM-dd>.<cardName>"
    static let todayDayCardDismissedPrefix = "Today.dayCardDismissed."

    // MARK: - School Year
    /// Month (1–12) the school year starts on. Default September.
    static let schoolYearStartMonth = "SchoolYear.startMonth"
    /// Day (1–31) the school year starts on. Default 1.
    static let schoolYearStartDay = "SchoolYear.startDay"
    /// Persisted active viewing lens token ("all", "year:2025", "cycle:2025").
    static let schoolYearSelection = "SchoolYear.selection"
    /// Whether elapsed-day counters start over on the first day of each school year (true)
    /// or run over the full history (false). Synced with the start date (`SchoolYearSync`).
    /// See `SchoolYearCounters`.
    static let schoolYearCountersResetAtYearStart = "SchoolYear.countersResetAtYearStart"
    /// Legacy: the date (as `timeIntervalSinceReferenceDate`) counters counted from, back when
    /// it was stored and could fall behind the school year. Only read as the mode's default
    /// when `schoolYearCountersResetAtYearStart` has never been written: present = on.
    static let schoolYearCounterEpoch = "SchoolYear.counterEpoch"
    /// Begin year of the last school year whose "start counters fresh?" prompt was answered,
    /// so the prompt appears once per school year.
    static let schoolYearCounterPromptAnsweredYear = "SchoolYear.counterPromptAnsweredYear"
    /// Begin year of the last school year whose carried-over year-plan sweep was run.
    /// Only drops the count badge in Settings — the button itself always stays.
    static let yearPlanCarryOverSweepYear = "YearPlan.carryOverSweepYear"

    // MARK: - Recall
    /// Days after a lesson's last recall (or mastery) before it becomes due for a spaced
    /// re-check. Default 90.
    static let recallSpacedIntervalDays = "Recall.spacedIntervalDays"

    // MARK: - Three-Year View
    /// Days without a presentation before an area is flagged "untouched" on a
    /// child's Three-Year View. Default 90.
    static let curriculumMapUntouchedDays = "CurriculumMap.untouchedDays"
    /// Per-area overrides of the above: `[area: days]`, because Art and Parsha have
    /// different rhythms than Math.
    static let curriculumMapUntouchedDaysByArea = "CurriculumMap.untouchedDaysByArea"
    /// Last zoom chosen on the per-child grid (`CurriculumZoom` raw value).
    static let curriculumMapZoom = "CurriculumMap.zoom"
    /// Whether the grids show key lessons only or every lesson
    /// (`CurriculumGranularity` raw value).
    static let curriculumMapGranularity = "CurriculumMap.granularity"

    // MARK: - Sidebar
    /// Dynamic per-group keys for the macOS sidebar's collapsed/expanded
    /// state: "Sidebar.expanded.<NavigationGroup.ID raw value>".
    static let sidebarGroupExpandedPrefix = "Sidebar.expanded."
    static func sidebarGroupExpanded(_ groupID: String) -> String {
        sidebarGroupExpandedPrefix + groupID
    }

    // MARK: - Albums
    /// Security-scoped bookmarks ([Data]) for the folders holding the guide's
    /// teaching-album PDFs. The PDFs stay where they live; the app only reads them.
    static let albumsFolderBookmarks = "Albums.folderBookmarks"
    /// Album filename → file modification date at last open, for "Updated" badges.
    static let albumsLastSeenModDates = "Albums.lastSeenModDates"
    /// Scene-restoration key for the Albums section's sidebar selection.
    static let albumsSidebarSelection = "Albums.selection"
    /// Content fingerprint → album filename, recorded at each load. Lets
    /// `AlbumIdentityRepair` recognise a renamed or moved PDF and carry the
    /// guide's bookmarks, notes, highlights, and ink across to the new name.
    static let albumsFingerprints = "Albums.fingerprints"
    static let checklistCollapsedSequences = "Checklist.collapsedSequences"
}
