# Work page

> **Working on it.**
> In short: one Work page in Plan › Lessons & Work, for iPad mini first, that lists each child's open work with three plain buttons, clears out the old work from September and October, and gives reports, projects and book clubs stages and a "+ New" sheet.

**CloudKit schema deploy to Production needed before TestFlight** (branch `work-page-nicknames` only; `work-page` has no schema change). Schema 29 adds two optional String fields on the private Lesson: `nickname` and `practiceLine`; backup format 51. Additive only. The steps used for schemas 26 to 28 (2026-12-04 and 12-07):
1. A throwaway, uncommitted Debug hook builds the container on one private store in the app's tmp folder and runs `initializeCloudKitSchema` against **Development** (`CLOUDKIT_ENVIRONMENT=Development`; a Production build refuses a schema run). The real notebook is untouched: check the real store files' dates before and after. Run the built executable directly. If the first run times out on the zone save ("a 30s wait failed"), retry once.
2. In CloudKit Console, check `CD_Lesson` gained `CD_nickname` and `CD_practiceLine` and nothing else changed.
3. Deploy Development to Production in the Console, only with Danny's explicit OK.
4. Then the build can go to TestFlight. The Daybook Assistant compiles the data model, so it needs an upload too.
5. `CoreDataSchemaVersionTests.expectedModelDigest` must be pasted from that test's failure message on the first test run (this session couldn't run tests); `Schema29MigrationTests` already holds schema 28's digest.

## Why

Danny asked for it on 2026-12-10 (10:50 PM ET), from the mockups in the Work page canvas (claude.ai artifact Dopw6vuzaz8innu8DReUbP). The Work half of Lessons & Work today is a pill row of states over a grid of cards; the guide has to read state words ("Needs checking", "Stale") to decide what to do. The new page asks one question per item: is it done, does she keep practicing, or is it set aside.

Danny's word the same evening: "Start building the rest while we work on the printed work list." So the printout (step 5 of the brief) waits; this branch builds everything else and leaves one stub for it.

## What it is

- **Where.** The Work half of Lessons & Work (`WorksAgendaView`, `case .work`) shows the new page (`Work/Page/ChildrenWorkView.swift`) in place of `LessonsAndWorkWorkView`. The Presentations and Reports halves, the Scheduled week under it, and the half's Chart and History (the existing list picker, `WorkspaceList`) stay as they are. No new sidebar row and no `NavigationItem` change.
- **Children down the left** (iPad and Mac): every enrolled child, with her open count and, in orange, how many of those are old ("1 old"). On an iPhone the same list is a menu at the top.
- **Her work, in two groups.** "After lessons" holds Practice and Follow-up. "Longer work" holds Reports, Projects and Book club. Each item says what it is (a tag), its title, and a small line: the lesson it came from, the due or meeting date, and who else has it.
- **Filter chips:** All / Practice / Follow-up / Reports / Projects / Book club. They narrow both the child list's counts and her items.
- **Three buttons on each Practice or Follow-up item:** Done / Keep practicing / Set aside. Each one logs through `WorkLogService` in one save, and the toast has Undo.
- **Clear-out banner** when open work assigned before November 1 exists: "N items from September and October are still open" and a Clear out button. The sheet lists those items by child, each with the same three buttons, and "Set all aside" at the bottom (one log, one Undo).
- **Longer work** shows its stages as a row of small labels with the current one marked, and a Next stage button. The stage moves every linked copy (one report, project or book club given to several children).
- **"+ New"** opens a sheet to start a Report, Project or Book club: kind, title ("Book" for a book club), one or more children, and a due date ("Meets on" for a book club).

## Choices

### The three buttons and `WorkStatus`

| Button | Status | Why |
|---|---|---|
| Done | `.done` ("Finished") | Closes the work with no verdict, as Done does everywhere else. Not mastery. |
| Keep practicing | `.keepPracticing` | The existing verdict. It **closes** this piece of work (it leaves the page) and tells the ready-for-next rules she isn't ready to move on (`ReadyForNextEngine+PreviousLesson.swift`, the Given sheet's "before you start" choices). The toast says so and has Undo. |
| Set aside | `.incomplete` | Closes it, logged and undoable through `WorkLogService`, so "Set all aside" really empties the clear-out banner. |

Set aside was the open choice. `restingUntil` was ruled out: a resting row stays open (so the September and October banner would never empty), needs a wake date the guide would have to pick, isn't set through `WorkLogService` (no Undo), and the Reports board already uses resting for "paused, coming back". `.incomplete` reads as "Incomplete" in History, which is honest for work put away unfinished.

A row several children share (a shared row, not linked copies) shows no buttons, only Open: a button under one child mustn't close it for the others (`WorkOwnership.Reader.isHersAlone`). The work's own page handles a part finished child by child.

### What counts as old

Open work whose `assignedAt` (else `createdAt`) falls before November 1 of the school year in progress (the year the year started in: from August on, this year; before August, last year). Due dates are not used. The rule is one small type, `ChildrenWorkRules.isOld(_:cutoff:)` and `oldCutoff(now:calendar:)`, so the banner, the child list's counts and the later printout agree. The banner says "from September and October" when every old item is from those months, else "from before November".

### New kind: Book club

`WorkKind.bookClub` (raw `"bookClub"`). An older build reads the unknown raw value as nil, which it shows as Practice; nothing crashes and nothing is rewritten. Every switch over `WorkKind` gets the case (`WorkTypes.swift`, `WorkCardTypes.swift`, `WorkChart.kind(of:)` leaves it out of the chart like reports). Claude's `assign_work` kind list gains `bookClub`. No Core Data schema change: `kindRaw` is a string.

`WorkKind.research` stays the stored value for a project and keeps its label "Project".

### Stages

`ReportStages` already keeps a report's stages as its steps. Its stage titles now depend on the kind (`ReportStages.stageTitles(for:)`):

- Report: Topic, Research, Writing, Ready, Presented
- Project: Plan, Working, Ready, Shared
- Book club: Read to the page, Written response, Met

Reaching the last stage closes every open copy as Finished, as a report's Presented always has; an earlier stage reopens a closed copy. A project or book club that already has steps of its own keeps them as its stages. The Reports board still lists reports only.

### "+ New" makes rows with no lesson

A report from a meeting comes from a report lesson; a project or book club has no lesson to come from, and the brief's sheet asks for none. The new rows carry an empty `lessonID` (as the kept project-session rows can). I checked what sweeps rows: the junk clean-up (`NotebookJunkCleanup`) and the orphan clean-up look at presentations, participants and completion records, never a work row's lesson, so nothing removes or flags them. The copies are linked with `WorkAssignmentService.link` (one `assignmentID`), so grouping never falls back to guessing by lesson. The creator is `ReportStages.startLongerWork(kind:title:studentIDs:dueAt:context:)`, beside `startReport`; `WorkRepository.createWork` is unchanged.

## Plain lines and nicknames: storage options

Danny's choices (2026-12-10, 10:54 to 11:00 PM): every printed item is one line the assistant can read aloud to the child as is: a small grey "Practice ·" or "Follow-up ·", then the bold nickname (the name he uses for the lesson with the children, "Racks and tubes", falling back to the lesson's name), a colon, and a short instruction to the child ("do a problem and write down what you used."), written once per lesson. A follow-up typed in shorthand gets Claude's plain-English rewrite each evening, the original kept. No separate adult line. The intro: "Practice means repeating a lesson until it comes easily. Follow-up means a task to do after a lesson. Each line is written so you can read it to the child as is. The bold words are what she calls the work." Nothing is stored yet and no schema changes on this branch. The printout reads them through `WorkPrintLine.nickname(for:)`, `practiceLine(for:)` and `plainTitle(for:)` (`Work/Page/WorkPrintLine.swift`), all nil for now.

Where they could live:

**A. New optional attributes (schema 29).** `Lesson.nickname: String?`, `Lesson.practiceLine: String?`, and `WorkModel.plainTitle: String?` for the follow-up rewrite. Each means exactly one thing, the lesson editor can show them under their own labels, and Claude's tools (`update_lesson`, `update_work`) can write them. Cost: three lines in `Backup/BackupEntityTable.swift` and a backup format bump (v51), the model edited in place (one model version), one Debug `-InitializeCloudKitSchema` run against Development, then a CloudKit Production deploy before a build that writes them ships. Lesson and WorkModel are private (not in the classroom share), so the Daybook Assistant is untouched.

**B. Fields that already exist (no schema change).** I looked at every text field on `CDLesson` (`Lessons/LessonEntity.swift`), `CDWorkModel` (`Work/Models/WorkModelEntity.swift`) and the lesson's sample works:

- Nickname: no field means it. `CDLesson.name` is the album title and the key many screens and Claude match on; `CDLesson.albumLessonTitle` is the album link's own title, rewritten by album linking. Neither can take a nickname.
- Practice line (the instruction to the child): `CDLesson.suggestedFollowUpWork`, `CDLesson.purpose`, `CDLesson.teacherNotes` and `CDLesson.writeUp` are free text the lesson editor already shows under other labels; overloading one would put the line in the editor under the wrong heading, mixed with what's there. `CDSampleWork.notes` is per sample work, and a lesson has several or none. (`CDLesson.materials` exists too, for the materials list.)
- Follow-up rewrite: `CDWorkModel.title` is the guide's own words, which the rewrite must keep, and `scheduledNote` belongs to scheduling. The one no-schema home is a note on the work (`unifiedNotes`) tagged, say, `plain title`, the way quick notes carry `to fill in`; the printout would read the newest such note. It works, but it shows in the work's notes and the child's Notes timeline.

**Precedence** (Danny, 2026-12-10, 11:04 PM), because some open work points at a lesson that doesn't match it (long division and multiplication facts filed under a racks-and-tubes lesson): each printed line takes the item's own `Work.plainTitle` first; then, for practice only, `Lesson.nickname` and `Lesson.practiceLine`; else the work's title. `WorkPrintLine.line(for:lessonName:)` holds that order. Draft nicknames for 63 lessons are in a project file, to be loaded once storage is settled, not on this branch.

**Leaning:** A, schema 29, when the printout is built: a nickname and a practice line have no honest home today, and a stuffed field would show under the wrong label. **Needs Danny's OK** before any schema change. This branch adds none: the helpers return nil, so the printout falls back to the work's title.

## Steps

1. Plan (this file). ✓
2. `WorkKind.bookClub`, kind-aware stage titles, `startLongerWork`, `ChildrenWorkRules` (filters, groups, buttons, old rule, banner words).
3. `ChildrenWorkView`: children column, her two groups, chips, banner, three buttons with Undo, Next stage.
4. Clear-out sheet, "+ New" sheet.
5. Wire into `WorksAgendaView`; stop showing the old grid's kind chips and sort controls for the Work half.
6. Tests in `Cosmic Daybook Tests/Work/ChildrenWorkRulesTests.swift`: status mapping, the old rule and banner words, book club and stage titles, `startLongerWork` linking. Compiled, not run.
7. One iOS build-for-testing after any other build on the Mac finishes; push `work-page`. No Mac build, no test run, no merge (the coordinating thread does those).

Later, not on this branch: the printout (iPad and Mac, Letter, "What each child is working on"); the nickname, practice-line and plain-title storage.

## What it could replace

If the trial goes well, the old Work half's files can go: `LessonsAndWorkWorkView.swift`, `OpenWorkGrid*.swift`, `QuietStudentsRail/Strip/Order.swift`, `WorkFilterChip.swift`, `BeforeLessonWork.swift`, the kind chip bar and the sort mode, and the Reports half (its board shows as the Reports chip here). They stay for now: a trial comes before cuts.

## Not checked

Nothing here has been run or seen on a device. Only the iOS build compiled; the Mac build and the tests were not run.
