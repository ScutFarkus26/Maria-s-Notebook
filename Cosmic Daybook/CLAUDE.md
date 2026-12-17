# CLAUDE.md - Cosmic Daybook

## Project Overview

Cosmic Daybook is a comprehensive teacher planning and classroom management app for iOS/macOS, built with SwiftUI. It helps Montessori educators manage students, lessons, work tracking, attendance, and classroom observations, and to read and search their own teaching albums.

**Tech Stack:**
- Swift 6.0 / SwiftUI
- Core Data + NSPersistentCloudKitContainer (two-store architecture)
- iOS 27.0+ / macOS 27.0+ / visionOS 27.0+ for the notebook. The Daybook Assistant's deployment target is iOS 18.0 (`project.pbxproj`), so in any file it compiles (about 90 notebook files, among them `Sharing/*` and `AppCore/Persistence/*`) an iOS 26 or 27 API needs `#available`.
- Xcode 27.2 (27B52) at `/Applications/Xcode.app` — the only Xcode installed, and what `xcode-select` points at, so `xcodebuild`/`xcrun` need no `DEVELOPER_DIR`

## Standing rule

**Look for a cut with every new feature.** (Danny, 2026-11-27; softened 2026-12-02.) A plan that adds a feature says what it could replace or remove, and Danny decides. This is a preference, not a gate: if nothing obvious goes, say so in the plan and the feature can still go ahead.

## Build & Run

```bash
# Open project
open -a "/Applications/Xcode.app" "Cosmic Daybook.xcodeproj"

# Build from command line.
# Builds and test runs name this checkout's own simulator by id (`~/.claude/bin/sim-lease`): since 2026-11-04 no
# simulator is called plain "iPhone 17" (every one is a leased, renamed copy), so `name=iPhone 17,OS=27.0` finds
# no destination and the build stops at once.
# Every command-line build goes through Scripts/locked_xcodebuild.sh (arguments as for xcodebuild).
# It takes the Mac-wide build lock that Tide's Scripts/build also takes (~/Library/Caches/xcodebuild.lock),
# so builds from either project take turns — two at once on this fanless MacBook Air turned a 48 s
# clean build into 255 s (2026-09-23) — and runs the build at `nice -n 10`, leaving the performance
# cores to Danny's own Xcode builds. Turns go in arrival order through ~/.claude/bin/build-turn, which
# says how many builds are ahead while it waits (the Build Queue menu bar app shows whose); after
# 15 min (BUILD_LOCK_WAIT) it gives up with exit status 75, which means "never started", not a build
# failure. Any other compile (`swift build`/`test`) goes through `~/.claude/bin/build-turn <command>`.
# COMPILER_INDEX_STORE_ENABLE=NO skips the IDE-only index store on CLI builds.
Scripts/locked_xcodebuild.sh -project "Cosmic Daybook.xcodeproj" -scheme "Cosmic Daybook" -destination "platform=iOS Simulator,id=$(~/.claude/bin/sim-lease)" \
  COMPILER_INDEX_STORE_ENABLE=NO build

# Run unit tests: build the app + test bundle once, then run (and re-run) without rebuilding.
# Test runs compile nothing, so they skip the lock, and run on this checkout's own iPhone 17 from
# ~/.claude/bin/sim-lease: on the shared "iPhone 17" two sessions' runs killed each other's apps. A hook
# refuses a test run aimed at a simulator by name.
Scripts/locked_xcodebuild.sh build-for-testing -project "Cosmic Daybook.xcodeproj" -scheme "Cosmic Daybook" -destination "platform=iOS Simulator,id=$(~/.claude/bin/sim-lease)" \
  COMPILER_INDEX_STORE_ENABLE=NO
nice -n 10 xcodebuild test-without-building -project "Cosmic Daybook.xcodeproj" -scheme "Cosmic Daybook" -destination "platform=iOS Simulator,id=$(~/.claude/bin/sim-lease)"

# The Daybook Assistant's phones: the assistants carry an iPhone SE (3rd generation) on iOS 26 and an
# iPhone 14 Pro Max on iOS 27. Check the Assistant on the SE leased on iOS 26.5, always with `--os 26.5`:
# without it sim-lease makes a second SE on iOS 27, and Danny keeps only one.
~/.claude/bin/sim-lease --type "iPhone SE (3rd generation)" --os 26.5

# In an agent worktree: the same recipes plus the three prefix-mapping settings, which take the
# worktree's path out of the compilation-cache keys so every worktree shares one cache.
# Build ONCE right after creating the worktree, before editing anything (see Build-setting rules).
Scripts/locked_xcodebuild.sh -project "Cosmic Daybook.xcodeproj" -scheme "Cosmic Daybook" -destination "platform=iOS Simulator,id=$(~/.claude/bin/sim-lease)" \
  COMPILER_INDEX_STORE_ENABLE=NO SWIFT_ENABLE_PREFIX_MAPPING=YES SWIFT_ENABLE_PROJECT_PREFIX_MAPPING=YES CLANG_ENABLE_PREFIX_MAPPING=YES build

# Install a Release build of main as /Applications/Cosmic Daybook.app: Danny's everyday copy, and the one
# the MCP bridge launches. Builds main's last commit in a throwaway worktree (never a working tree), keeps
# the archive + dSYM in Xcode's Organizer, refuses while the installed copy runs, saves the old copy to the
# Trash as a zip (an app bundle there gets registered again), and drops dead LaunchServices registrations.
# Before the swap it opens the old copy hidden with -CosmicDaybookClearReminders YES so its pending reminders
# go with it: macOS counts the new copy as a different sender, which can't cancel the old one's (2026-11-13).
# A Debug build on the Mac sets up no reminders for the same reason (ReminderCopyPolicy).
# Run it after merging to main.
# Schema 21 not rolled out yet (2026-10-25): don't run this until the Hebrew birthdays roll-out row in Tide is done.
Scripts/install_release.sh

# Archive the Daybook Assistant (iPhone-only, portrait) for TestFlight: the checkout's last commit, with a
# timestamp build number (YYYYMMDDHHMM) passed as CURRENT_PROJECT_VERSION; the project itself keeps 1.
# Refuses uncommitted edits to tracked files. Upload from Xcode's Organizer. Run it outside the sandbox.
Scripts/archive_assistant_testflight.sh

# Re-render the Daybook Assistant's three flat appiconset PNGs (light, dark, tinted) from its .icon layer
# SVGs (Check.svg, Rule.svg). Re-run after editing either SVG so both icon sets keep the same art.
swift Scripts/render_assistant_icon.swift .

# Clean-build timing baseline (compare against docs/Technical notes/Performance baselines/).
# Caching off, or a "clean" build of an already-built tree is a cache replay, not a compile; BUILD_NICE=0
# so the number is not a low-priority one.
BUILD_NICE=0 Scripts/locked_xcodebuild.sh -project "Cosmic Daybook.xcodeproj" -scheme "Cosmic Daybook" -destination "platform=iOS Simulator,id=$(~/.claude/bin/sim-lease)" \
  COMPILER_INDEX_STORE_ENABLE=NO COMPILATION_CACHE_ENABLE_CACHING=NO -showBuildTimingSummary clean build

# After `git worktree remove`, list the DerivedData folders whose worktree is gone (~2.3 GB each;
# with the shared cache a new worktree's first build no longer needs them) and move them to the Trash.
for d in ~/Library/Developer/Xcode/DerivedData/Cosmic_Daybook-*; do
  p=$(/usr/libexec/PlistBuddy -c "Print :WorkspacePath" "$d/info.plist" 2>/dev/null); [ -e "$p" ] || echo "$d  ($p)"; done
```

**Build-setting rules** (reasons and measurements: `docs/Technical notes/BUILD_SETTINGS.md`):
- Leave the scheme's `-InitializeCloudKitSchema` unchecked except for one run after a model change.
- Change `CLOUDKIT_ENVIRONMENT` only at project level, never per target or file.
- Don't override explicit modules, incremental Debug, DWARF Debug info, compilation caching or `-driver-batch-size-limit 70`.
- Agent worktrees: build once before editing.
- Extensions live in their own files. Prototype a new entity member as a `private func` in the file that uses it, and promote it once it settles.
- A script build phase, if one is ever added, must declare input and output file lists.
- Every `#Preview` body lives in a `private struct <File>Preview` that the macro calls.

## Project Structure

```
Cosmic Daybook/
├── AppCore/          # App entry, bootstrapping, dependencies, routing, commands
│   ├── Persistence/  #   CoreDataStack, database errors, CloudKit configuration
│   ├── RootView/     #   Root navigation: sidebar, tabs, detail, sheets
│   ├── Windows/      #   Window registration and detail-window plumbing
│   ├── Theme/        #   AppTheme, AppColors, spacing
│   └── SampleClassroom/ # Sample-class seeder
├── Models/           # Cross-feature NSManagedObject subclasses (single-feature entities live in their feature), and the kept entities of features taken out 2026-11-21/22 (Projects, Book Club, Community topics, Issues, Resources, Stories, Procedures, Going Out, recall checks, parent communications)
├── Repositories/     # Data access repositories
├── Services/         # Cross-feature infrastructure and system integrations
│   ├── Sync/         #   CloudKit status, persistent history, dedup, synced preferences
│   ├── Tide/         #   To-do sharing with Tide (client, sync engine and service)
│   ├── Search/  Calendar/  Photos/  System/  Migrations/  MCPServer/
│   └── Progression/  #   Lesson progression shared by Lessons, Planning, Presentations, Students, Work
├── Components/       # Reusable SwiftUI used by two or more unrelated features (Toast/, WaitingStudents/, Shared/…)
├── Utils/            # Extensions/, Formatting/, SwiftUI/, Visibility/, Files/, CoreData/, Platform/, Diagnostics/
│
├── Students/         # Student roster, the child's page (Overview / Learning / Notes), meetings, notes; Learning/ (strands, recent lessons); Guardians/ (guardians, their edit sheet and list)
├── Lessons/          # Lesson library, detail, attachments, scope map (Parsha left the library 2026-12-04)
│   └── Checklist/    #   The Class Grid's Checklist view: Views/, Model/, ViewModels/
├── Work/             # Work items and check-ins (practice is a check-in with minutes)
├── Presentations/    # Presentation scheduling, queues, sessions, record index
├── Attendance/       # Attendance: Store/, Rules/, Views/, Tile/, Email/, Reports/, Insights/, Delight/
├── Planning/         # Planning tools: Up next, the ready queue, plan-next-lesson (the AI lesson planner was retired 2026-12-04)
├── Groups/           # Groups page: who is ready for the same next lesson, sequence ladder
├── Today/            # Daily hub views, view model, and support
├── Todos/            # Todo models, the new and edit forms, and support (no Todos screen since 2026-11-22)
├── Notes/            # Observation browsing, editing, quick capture, and the lesson's quick note (QuickNote, LessonQuickNote*)
├── ObservationMode/  # Developmental traits and observation quick tags
│
├── Albums/           # Teaching-album PDFs: Library/, Search/ (index and search Claude uses), Detail/ (the Original album reader), LessonLinks/
├── ClassGrid/        # The Class Grid (Students › Whole class › Record): strand rows that unfold to the Checklist's lessons, over one engine (Engine/)
├── CurriculumMap/    # The loader/store/types the Class Grid and the child's Learning tab read (the per-child Three-Year View was replaced by Learning, 2026-12-04)
├── Logs/             # Attendance and meetings log views (Attendance's List, Meetings' History)
├── Orders/           # Kept entity only (CDOrderItem): Restock was taken out 2026-12-10
├── Parsha/           # The Jewish school add-on (Settings › Add-ons, synced, off hides): Hebrew dates and parsha, lessons through a Jewish lens (ParshaConnection) and adapted lessons, This week (Today card and sheet), the Parsha year map, the Kodesh teacher's schedule (Kodesh/); plan docs/Plans/Plan - Jewish school add-on.md
├── MergedClasses/    # The Merged classes add-on (Settings › Add-ons, synced, off hides): the other class, the teacher's times with them, the subjects and small-group size Up next plans for them (MergedClassesAddOn is the one gate; attendance never reads it); plan docs/Plans/Plan - Merged classes add-on.md
├── PerpetualCalendar/# Calendar notes
├── Schedules/        # Schedules: rooms' and people's weekly blocks, one-day changes, the guide's lessons (Model/, Services/, Views/); old Schedule/ScheduleSlot files kept unused
├── Supplies/         # Kept entities only (CDSupply, CDSupplyTransaction, their enums): Restock was taken out 2026-12-10
│
├── SchoolYear/       # School-year lens: store, picker, scoping, rollover grades
├── Sharing/          # CloudKit sharing (classroom collaboration)
├── Siri/             # App Intents, Siri attendance, Spotlight indexing
├── Backup/           # Backup & restore
├── Settings/         # App configuration, six categories (`SettingsCategory`, Add-ons since 2026-12-04; a saved Templates pick lands on School Year): Classroom/, Sync/, Intelligence/ (the Connections category: Siri, Calendar, Tide, Claude Desktop), DataManagement/, Preferences/, Dashboard/
├── AppIcon.icon/     # App icon
├── Assets.xcassets/  # Asset catalog
└── CosmicDaybook.xcdatamodeld/ # Core Data model

Daybook Assistant/    # Assistant iPhone app (tabs Attendance, Schedule): Attendance/, Schedule/, Onboarding/, Siri/, Reminders/, Sync/, FrontDesk/, Wallpaper/
                      # (also compiles ~90 notebook files by path; see project.pbxproj)
Cosmic Daybook Tests/ # Feature-mirrored test target
Scripts/              # Build lock, install/archive, structure and unused-code checks
Documentation/        # manuals (Manuals/) and their PDFs (Generated/) only
docs/                 # everything else; start at docs/Start here.md (plans and status); old doc paths in code comments: docs/Old names.md
```

Sidebar/tab grouping lives in `RootView.NavigationGroup` (`AppCore/RootView/RootView+NavigationGroup.swift`); `NavigationGroupTests` pins it, and pins every `NavigationItem` raw value (they are persisted — never rename one; alias a retired case via `NavigationItem.aliases`; `landing` / `ScreenLanding` opens it on the right view of its replacement). Three groups, six rows (slim sidebar, 2026-12-12: Today, Up next, Work · Students, Lessons · Settings); every other row is an alias with a landing: Meetings, Notes and the Class Grid open Students (Whole class › Notes or Record), Calendar and Schedules open their Settings pages, the rows of features taken out open Today, Students or Lessons, and This Week's Parsha and the Parsha Calendar land on Today's This week sheet. Plan: `docs/Plans/Plan - Slim sidebar and Garden.md`.

## Architecture

MVVM with services on `NSPersistentCloudKitContainer` (private and shared stores, `CoreDataStack.swift`). Data access has two layers: `Repositories/*` (per-entity writes, typed reads) and `Services/DataQueryService` (reads across entities); never hand-roll a whole-table `CDFetchRequest`. Swift 6 strict concurrency; CPU-heavy work that leaves the main actor is `@concurrent` and takes only `Sendable` arguments. Detail: `docs/Technical notes/ARCHITECTURE.md`.

## Data Model

98 entities (schema 29): 71 private (64 in use and 7 retired: ClassroomJob, JobAssignment, NoteTemplate, PracticeSession, Reminder, TodoSubtask, TodoTemplate, listed in `CoreDataStack.retiredEntities`, class names blanked, rows kept, not backed up), 15 in the classroom share, 12 dormant tombstones (schema 23 turned the four track entities into tombstones so sync history survives the migration). Schema 24 adds `WorkCheckIn.durationMinutes` (practice minutes). Schema 25 (domain logic fixes) adds the `LevelChange` entity, `WorkModel.assignmentID` and `isSharedRow`, optional `needsPractice`/`needsAnotherPresentation`/`manuallyUnblocked` on LessonPresentation, `Guardian.personID`, and the classroom time zone and session dates on the shared AttendanceEmailSettings. Schema 26 (library essentials) adds the private Strand, StrandPick and ParshaConnection, and Lesson.strandID, isTeacherNote and parshaConnections. Core Data rules: `CD` prefix, no unique constraints, enums as raw `String`, foreign keys as `String`, every property optional or defaulted, `modifiedAt` for conflicts. Fourteen features taken out on 2026-11-21/22 kept every entity, backup row, preference key and note link (not retired, still backed up): the list is DATA_MODELS.md › Kept, no screen; never delete their entities or drop their backup rows. Schema 27 (lessons essentials) adds the private UpNextMark (Up next's marks, moved from iCloud key-value storage) and LessonPresentation.outcome. Schema 28 (meeting rhythm) adds the shared Student.meetingRhythmDays (nil default, 0 Off, else school days; `Students/Meetings/Rhythm/MeetingRhythm.swift`). Schema 29 (work page) adds the private Lesson.nickname and practiceLine, the printed work list's words (`Work/Page/WorkPrintLine.swift`). Integrity rules and the entity table: `docs/Technical notes/DATA_MODELS.md`.

## Sharing Model

- **Lead Guide** — full read/write on everything; the only role that sets up sharing (on the Mac only) or locks a day
- **Assistant** — the Daybook Assistant: reads the classroom share, writes attendance on any unlocked day and sets her own name (`ClassroomNames`). An assistant added as View only (the Add Member picker no longer offers it, but older members may hold it) changes nothing: attendance refuses. (Restock, her staples and office run, was taken out of both apps on 2026-12-10.)
- These roles are app conventions, not access control: CloudKit enforces only the share participant's permission, over all 15 share types. "Attendance and your own name only", "only the guide locks" and "a locked day refuses edits" hold because the apps enforce them (`ClassroomPermissions`, `CDAttendanceStore`), and `recordedBy`/`recordedByName` are stamped by the writing device.
- Classroom share (15 types, listed in `CoreDataStack.sharedEntityNames`; schema 28 is current): Student (schema 21 adds `bornAfterSunset`, which moves the Hebrew birthday a day; schema 28 adds `meetingRhythmDays`), AttendanceRecord, NonSchoolDay, SchoolDayOverride, AttendanceDayLock, AttendanceEmailSend, AttendanceEmailSettings (schema 12), Supply, SupplyTransaction, OrderItem (schema 15), ClassroomPerson (schema 16: the name each person sets, looked up when a line is worded; `ClassroomNames` is the only reader and writer), and the four Schedules types TimetableLane, TimetableBlock, TimetableChange and TimetableBooking (schema 20: only the guide's devices write them, assistants read)
- **This school year only (2026-09-30):** students who are enrolled or left during this school year, and attendance from its first day on (`ClassroomShareScope`). The first day is the school-year start, or the school session's first day (Settings › School Year) when that falls earlier; a session can only move the cutoff earlier, never later, so setting one takes nothing out of the share (scope version 2, schema 25). Last year leaves the share only by the Mac's Settings › Classroom sharing › Remove Last Year from the Share (`ClassroomShareRelease`). See CloudKit.
- Everything else is the guide's own (70 types, 7 of them retired): lessons, notes, work, todos, projects, meetings, ClassroomMembership, …

## Siri (App Intents)

Rules: `docs/Technical notes/SIRI.md`. Apple allows 10 App Shortcuts per app and the notebook is at 10 (the Assistant 6, since Restock's three went on 2026-12-10): adding one means merging another.

## Code Conventions

- Use `@Observable @MainActor` for ViewModels (NOT `ObservableObject`)
- Use `@MainActor` for services and repositories
- Entity classes use `CD` prefix
- Prefer composition over inheritance
- Follow existing naming: `*ViewModel`, `*Service`, `*View`, `*Entity.swift`
- Keep views focused; extract complex logic to ViewModels
- Use `safeFetch`/`safeSave` extensions for data operations
- Use `async/await` and `Task.sleep(for:)` for delays (NOT `DispatchQueue`)
- Use `NSFetchRequest` + `NSPredicate` for queries (NOT `@Query` / `#Predicate`)
- Use `@FetchRequest` in views for reactive data binding
- **Plain English on screen** (plan: `docs/Plans/Plan - Plain English messages.md`): every message the apps show says what happened and what to do, in everyday words. Never put `error.localizedDescription`, `"\(error)"`, codes, IDs, paths or type names into UI text; log them, and put any worth keeping under `TechnicalDetailsDisclosure`. Errors go through `AppErrorMessages` (`userMessage`, `sharingMessage`, `importMessage`, `backupMessage`, `syncMessage`). The on-device Apple Intelligence features and the Command Bar were taken out on 2026-12-11. `SaveCoordinator.save`'s `reason:` is a log label, never shown; pass `alertOnFailure: false` when the screen shows its own message.

## Auto-Research

At the start of each conversation, before writing or modifying any code, search the web for Apple's current documentation on the frameworks relevant to the task (Swift, SwiftUI, Core Data, CloudKit, Combine, Foundation, etc.). Focus on:
- **API currency:** Identify any APIs this project uses that Apple has deprecated or replaced. When a newer API exists, use it — but respect the project's deployment target (iOS 27.0+ / macOS 27.0+).
- **Correct signatures and types:** Verify method signatures, parameter types, return types, and property wrappers against current docs. Do not guess or rely on training data — confirm from the source.
- **Apple-recommended patterns:** Follow Apple's documented patterns for concurrency (`async/await`, `@Sendable`, actors), data flow (`@Observable`, `@Environment`, `@FetchRequest`), and lifecycle (`@main`, scene phases, background tasks).
- **Warning elimination:** Treat every compiler warning as a bug. If Apple's docs show a warning-free way to accomplish something, use that approach. Pay special attention to: strict concurrency warnings, deprecated API usage, implicit `self` captures, unused variables/results, and `Sendable` conformance.

## Standards

- **Zero warnings policy:** All code must compile with zero warnings. Before proposing a change, consider whether it could introduce deprecation warnings, concurrency warnings, or type-safety warnings — and avoid them proactively.
- All code must pass SwiftLint (see `.swiftlint.yml`). A hook runs it automatically after edits.
- Unused code: `Scripts/periphery-scan.sh` indexes macOS and the iOS Simulator and runs Periphery with `.periphery.yml`,
  which lists its false positives here. Confirm a hit by deleting it and building both platforms plus a Release
  build: no Debug build compiles `#if !DEBUG`, so neither the index nor a
  Debug build sees code used only there. Periphery can also miss dead code (2026-09-25 it kept two unreachable
  view clusters alive). The script builds without the shared compilation cache on purpose: its prefix mapping
  records index paths as `/^src/…`, which Periphery can't match, and from 2026-09-27 to 2026-09-30 that made
  every scan print `[]`. Treat an empty report with suspicion.
- Follow Swift 6.0 strict concurrency rules — no shortcuts, no `@unchecked Sendable` unless absolutely necessary and documented.
- Follow Apple Core Data + CloudKit conventions.
- Use platform-appropriate APIs for the deployment target. Do not use availability checks (`if #available`) for APIs that are baseline at iOS 27.0+.

## CloudKit Notes

Rules: `docs/Technical notes/CloudKit/CLOUDKIT_GUIDE.md`. Never `CKContainer.default()` (use `CloudKitConfigurationService.container`); never move shared records with `container.share(_:to:)` or take one out of the share except through `ClassroomShareRelease`; schema changes are additive-only and, after a model change, need one Debug Development `-InitializeCloudKitSchema` run before the Production deploy; attendance writes go through `CDAttendanceStore`.

## Albums (teaching-album PDFs)

Rules: `docs/Technical notes/ALBUMS.md`. The PDFs stay where they live; never copy them into the container. Since 2026-12-11 there is no Albums section: an album is read in a lesson's Original album tab (`AlbumPageReader`), searched from the Lessons search field, and its folders are in Settings › Intelligence › Albums; the album index and search stay for Claude's album tools.

## MCP Server (Claude Desktop)

Rules: `docs/Technical notes/MCP_SERVER.md`. Every write goes through the service the in-app control uses, never straight to Core Data; every tool gets an `MCPToolAnnotations` and a line in `MCPToolRegistryTests`. 63 tools (56 after the 2026-11-22 feature cuts, plus the Up next trial's `up_next`, `set_target` (2026-11-28) `mark_ready` (2026-11-30) and `set_strand` (2026-12-04), and the library clean-up's `library_census`, `compare_census`, `merge_lessons`, `undo_merge` and `rehearse_merge` (2026-12-04)) plus the Jewish school add-on's `parsha_week` (66), less Restock's `list_supplies`, `adjust_supply` and `mark_supplies` (2026-12-10): 63 tools (`update_lesson` sets the parsha links), plus the Up next running list's `set_day_times`, `arrange_up_next` and `notes_for_claude` (2026-12-10): 66 tools, then `present_again` and `keep_together` (68), and `up_next_exceptions` (2026-12-13): 69 tools, and `up_next_settings` (2026-12-14): 70 tools, and `update_meeting_entry` (2026-12-16): 71 tools; a retired name answers with a sentence from `MCPNotebookTools.retiredTools`.

## Up next settings

Settings › Up next (plans `docs/Plans/Plan - Up next rules in Settings.md`, then `docs/Plans/Plan - Up next in three layers.md`): one page in four parts, The basics, More rules (with Meetings), Special cases, and AI assistant (only while Claude is connected); momentum, variety and the strand wait limit are always on. How Up next plans a day (every value in `UpNextSettings`, kept in iCloud key-value storage by `UpNextSettingsStore`: the four old keys, `UpNext.rules` (JSON) and `UpNext.rulesSchedule` for Tomorrow only and Going forward), Special cases (`UpNextException`, kept as Up next marks under `UpNext.exceptions`; older keep-together pairs still count; ten kinds, ends by date or on their own, the newer wins a clash; the assistant's suggestions, ideas and proposals are records-only marks the planner never reads), Subjects and strands, Not a lesson. With every setting at its standard the planner must plan exactly as before: `UpNextParityTests` checks 300 seeded classes against fingerprints taken from the old engine; a change to the planner that moves them is a behavior change, not a refactor.

## The lesson loop

A quick note is an ordinary note tagged `to fill in`, linked to the lesson and its children (`Notes/QuickNote.swift`; `update_observation` drops the tag when it replaces the words). Recording a lesson makes no check-in, on any path (Claude's `record_presentation` included, since 2026-12-04); each recorded child's row carries her outcome (`LessonPresentation.outcome`, schema 27). The day the presentation's own sheet offers follows `Work/Support/PracticeCheckInTiming.swift`: the school day before the child's next planned lesson in that sequence, else three school days after; planning a later lesson (or moving one to a new day, or adding a child) moves the earliest open check-in on earlier work to the school day before it, only when none falls by then, never a due-date check or a done one, and never before the next school day after the work was set. The 3:45 pm school-day Claude chat ("End of the school day") reads `schedule_for_range` › `unrecorded`. Design: `docs/Plans/Plan - Cut unused features and close the lesson loop.md`.

## Restock (taken out 2026-12-10)

Restock left both apps on 2026-12-10 (`docs/Plans/Plan - Take out Restock.md`): no screen, Today card, sidebar row, Claude tool, Siri phrase or Assistant tab. Its three entities (Supply, SupplyTransaction, OrderItem) stay in the model, the classroom share and backups, untouched; nothing writes them. `docs/Technical notes/RESTOCK.md` describes how it worked. `ClassroomStores.destinationStore` (once `RestockService`'s) picks the store a new classroom row goes into.

## ParentLocker (attendance to the school)

Rules: `docs/Technical notes/PARENTLOCKER.md`. The password stays in the Keychain only; Debug builds and test runs never save to ParentLocker (`ParentLockerSavePolicy`); check it on a simulator with `-ParentLockerPreview YES`, never with a Debug build on the Mac (it opens the live notebook).

## Backup System

Format v51; rules: `docs/Technical notes/BACKUP_SYSTEM.md`. A new entity or attribute needs a line in `Backup/BackupEntityTable.swift` and a format-version bump; merge restore is an upsert, never delete and reinsert.

## Todos for Danny

Todos go in Tide: the Daybook Assistant's own in `Areas/App Development/Daybook Assistant/To do.md`
(from 2026-10-04), Cosmic Daybook's and those about both apps in
`Areas/App Development/Cosmic Daybook/To do.md`. Add them with Tide's `add_action`,
giving the file and one of its five headings:

- `Release` — getting a build onto devices or TestFlight, uploading an archive, importing data into CloudKit.
- `Check on a device` — by-hand checks of something built ("try", "click through", "after the roll-out, check…").
- `Build & fix` — code work for a later Claude session, and cleanup of bad data.
- `Review choices` — mainly deciding: confirming choices in a DECISIONS or progress doc. "Try it, and review" is a Check.
- `Someday ideas` — features not committed to.

Put a row last in its heading unless it is urgent or blocks the rows below it;
the file's first two open rows are this app's next actions. A row for another
of Danny's apps goes in that app's folder; the full rules are in
`~/Documents/My Documents/Areas/App Development/About App Development.md`.
