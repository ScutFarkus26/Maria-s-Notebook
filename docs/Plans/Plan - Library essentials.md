# Library essentials

> **Working on it.** (building from 2026-12-04 on branch `library-essentials`, from `today-one-list` with main merged in; not merged, no TestFlight)
> In short: the lesson library cut to its essentials: remade pages open where Danny teaches and print, library checks, strands as real records, the old pages slot / album guesser / AI planner / Parsha-in-the-library retired, a pages-first library screen, cultural strands children ask for, and a Class Grid by strand.

This file is the handoff: a fresh session reads it and continues from the first unticked box in the Progress list at the bottom.

Design (claude.ai, Danny's): plan https://claude.ai/artifact/Jx31ycErtVnuNnakZprs62, mockups https://claude.ai/artifact/FD6vxxk8DZeiQ43kewsYWU. Danny approved the whole plan on 2026-12-03 at 10:23 PM ET, with these changes to the claude.ai plan (they win where the two disagree):

- He teaches from the iPad but wants a Print button.
- **Strands become real records** (the claude.ai plan said "not yet").
- Retire the old single pages-file slot and the album-page guesser.
- Retire the AI lesson planner.
- **Take Parsha out of the lesson library** (the claude.ai plan said keep). Parsha data and the Parsha screens outside the library stay; Judaic studies will be rethought later as a separate add-on.
- The attached lesson write-up PDFs are being replaced with new versions (names and order unchanged), so replacing a file must keep its main-file star.

## The cut

Standing rule (CLAUDE.md): every feature names a cut.

- The old single Pages file slot on a lesson (`pagesFileBookmark` / `pagesFileRelativePath`): moved into attachments by a migration, then no longer read or written. Attributes stay in the model (CloudKit is additive-only).
- The album-page matcher (`Albums/LessonLinks/LessonAlbumMatcher.swift`, its review sheet and scoring). Plain "open album at page N" links stay, settable by Claude.
- The AI lesson planner (`Planning/AIPlanning/*` and its entry point). Its entity stays, kept with no screen.
- Parsha inside the library (`Lessons/Parsha/*` where nothing outside uses it, the Parshas toggle, `parshaKey` use in library screens, the Parsha exception in the duplicate-name check). `parshaKey` and the top-level `Parsha/` screens stay.
- The scope-map pill view as the library's home (kept as an Overview button), and the Three Years / Children tabs, scope-map progress dots and Sequence Recap folded into the Class Grid's "by strand" mode.

## Rules for this build

- No merge to main, no TestFlight, no writes to the live notebook. Debug builds on the Mac open the real notebook, so the Mac app is built but never run, and tests run only on this checkout's leased iPhone simulator.
- One schema bump (25 → 26) and one backup format bump (47 → 48) for everything. No `-InitializeCloudKitSchema` run: that and the Production deploy are Danny's steps.
- Clean-up of live data (renames, merges, teacher-note marks) is done later by chat with Danny's approval per batch, never by this build.
- Each step is committed with a plain-English message and pushed. The full notebook and Assistant suites run at each phase end.

## Design

### Step 1: Pages where Danny teaches (claude.ai Phase 1)

- **Plan document fallback.** `Today/Support/TodayLessonsLoader.swift` (`hasPlanDocument`): a lesson with no starred main file uses its newest attachment titled "… remade album pages" (else its first PDF).
- **Attach stars remade pages.** `attach_file_to_lesson` makes a "remade album pages" file the main file when the lesson has none. When a new file replaces an old one (same title, or the new `replace` option), the new one keeps the main-file star and the old one is removed.
- **One-time launch pass** stars existing remade-pages files on lessons with no main file (a done flag, cleared by restore).
- **Open pages** on Today's rows and the Up next strip, with the strand place ("Lines 3 of 3").
- **Album page in a side panel** instead of switching to the Albums screen.
- **Print.** Print the next school day's lesson pages in one go (one combined job), and print from a lesson's page view. iPad uses the system print sheet; Mac the print panel.

**As built.**
- The one rule is `Lessons/Attachments/LessonPlanDocument.swift`: the star when it points at a file the lesson still reaches, else the newest (by attached date) lesson-level file titled "… remade album pages", else the earliest lesson-level PDF; the old pages slot still counts. Sequence- and area-wide files count only when starred, so one area PDF doesn't give every lesson pages. Today's row, its opener and Print use it.
- `attach_file_to_lesson`: a same-title file is now replaced by default (`replace_existing: false` refuses); `replace` names the file to replace by id or title. The replace keeps the same record, so its star and place stay; the old file goes to the Trash as before.
- Launch pass `Services/Migrations/RemadePagesStars.swift`, flag `remadePagesStarsDone`, cleared by restore and Re-download.
- Today's rows show "Open pages", or "No pages yet" with "Album page"; compact rows now show the strand place. The Up next strip has had no lesson cards since 2026-12-03, so its Open pages is the Lessons list's rows (see Questions).
- On an iPhone "No pages yet" is left off (no room); the Album page button says it to VoiceOver.
- `Albums/Detail/AlbumPagePanel.swift`: the album page in an inspector (a sheet on a compact iPhone) from Today's rows and the Lessons screen's Show in Album, with Open in Albums. Left as they were: the lesson detail's Album row still switches to Albums (the detail also opens in its own window, which has no panel), and the presentation sheet's Open Lesson File still reads only the old pages slot and opens in Pages; Step 4 retires that slot.
- Print: `Utils/Platform/PDFPrinting.swift` and `Today/Support/NextDayPages.swift`. Print tomorrow's pages is a printer button in the Up next strip's top row; Print… is in the Files card's row menu (PDFs) and Print Pages… in a Today row's menu. The app has no in-app page viewer (Quick Look on iPhone and iPad, the Mac's default app), so those menus stand in for "where pages are viewed". The print UI itself was not tried.

### Step 2: Library checks (claude.ai Phase 2, app part)

- `data_checks` gains library checks, also on its Settings screen: same name in two strands, near-duplicate names, placeholder names ("unnamed in the album"), strand names one letter apart, upcoming Up next lessons with no pages.
- `find_lessons` prints prerequisites.
- The safe clean-up tools (Danny, 2026-12-04; design in `Plan - Library clean-up safely.md`): read-only `library_census` and `merge_lessons` (dry run, every reference re-pointed, retire not delete, undo list, forwarding of old lesson links). Built after step 3 so they cover strand records too.
- Renaming a strand carries over its order and children's current Up next strand.

**As built (2026-12-04, first part; the strand-rename carry-over waits for Step 3's strand records).**
- `Lessons/Library/LibraryChecks*.swift` is the one place the checks live: pure over `Item` copies (so the lesson list is whatever the caller passes), six checks, each with a plain heading and a count, each finding naming its lessons (name, area › sub-area). Same name in two strands (exact after case, spacing and punctuation); near-duplicate names inside an area (same letters with different spacing, or one letter apart from 8 letters, two from 14; never a digit, a short last word like "A" or "II", or a plain plural "s"); placeholder names (a small constant list plus "Lesson 1" style); strand names in an area alike by spacing/case or one letter (6 letters up); album order (per strand and album, the longest run already in page order stays and the rest are listed, with their number in the strand and album page; read-only, nothing reordered); and lessons planned (not given) from today through the 7th school day after it with no pages by `LessonPlanDocument.attachment(for:)`. Up next's picks are ordinary plans, so the plan check covers them. No Parsha exception was added; the existing same-name logic (`LessonRepository.participatesInNameUniqueness`) is untouched.
- `data_checks` gains `check: library` (and runs it in the full run); Settings › Sync and backup gets a Library check card (`LibraryCheckCard`, runs on a tap, expandable rows).
- `find_lessons` lines end ` · needs: <names>` (`LessonPrerequisiteNames`), in search results and area listings; unresolved ids are skipped. `MCP_SERVER.md` updated.
- Print: a printer button is always in Today's toolbar (iPhone and iPad bar, Mac toolbar) and File › Print Tomorrow's Pages is the Mac command; both call `NextDayPages.printAndTell`. The Up next strip's button was removed so there is one place.

### Step 3: Strands as real records (schema 26)

- New `Strand` entity (`CDStrand`): `id`, `name`, `area`, `orderIndex`, `upNextModeRaw` (optional: nil = the subject's setting), `needsStrandID` (optional "needs strand X first"), `modifiedAt`. Private store. Ids are stable from normalized area + name, so two devices migrating before sync make the same strand, and a dedup pass merges any twins.
- `Lesson.strandID` (String). Lessons keep their `area` / `sequence` text, written alongside the strand link, so the many readers of those fields keep working.
- Children's current Up next strand and strand order move from iCloud key-value settings into the notebook (`StrandPick` records, or fields on the child: decided in the step's commit), so they sync and are backed up. The old keys are read as a fallback and never deleted.
- Planned in the same schema change (question still open with Danny; drop before merge if he says no): per-lesson `isTeacherNote` ("teacher note, not a lesson") and `bigGroupOK`, moved from `UpNextLedger`.
- **Parsha connections** (Danny approved in the Judaic add-on design thread, 2026-12-03 10:46 PM): a `ParshaConnection` entity (`CDParshaConnection`) linking one lesson to one parsha or chag, so a lesson can have many. Fields: `id`, `lesson` (to-one, inverse to-many `parshaConnections` on Lesson, nullify on delete), `key` (a `HebrewParshaService` parsha key, or a chag key like "chanukah", "pesach"), `kind` ("parsha" or "chag"), `note` (optional: how to apply the lesson that week), `createdAt`. Private store, all optional or defaulted. Migration: a lesson that is not itself a Parsha lesson (area / sequence not "Parsha") but has a `parshaKey` gets a connection for that key; `parshaKey` stays in the model. Backup, census and (if cheap) Sample Class include it. No screens (the add-on comes later: mockups https://claude.ai/artifact/NJP3qxUARV365ZwhoFGMev). If it risks the library build, it's left out and reported.
- Migration builds strands from today's area / sub-area text. A test runs it on a copy, never the real notebook. Sample Class seeder and backup / restore keep working.

**As built (2026-12-04, schema 26, backup format 48; commits ca9b2d958 and 61dd39f0c, and the take-back fix after them).**
- Three private entities and three `Lesson` fields, all optional or defaulted: `Strand` (`CDStrand`: `name`, `area`, `orderIndex`, `wholeClassForNow`, `upNextModeRaw` and `needsStrandID` kept for later, `createdAt`, `modifiedAt`), `StrandPick` (`CDStrandPick`: `studentID`, `subjectRaw`, `strandID`, `orderIndex`), `ParshaConnection` (`CDParshaConnection`: `key`, `kind`, `note`, to-one `lesson`), and `Lesson.strandID`, `Lesson.isTeacherNote`, `Lesson.parshaConnections`. The model is still the one version, `CosmicDaybook 2.xcdatamodel`, edited in place. (The brief said four entities; it named three, and three were built. `bigGroupOK` was dropped by decision 2.)
- `StrandService` is the one writer. A strand's id is stable from its area and folded name, so two devices make the same record and the same-id dedup folds them (`mergeStrand`); `mergeTwins` folds different-id twins onto the older one. `assign` keeps `Lesson.strandID` in step on every write path (a new lesson through `LessonRepository`, the lesson editor, a drag to another sub-area, MCP `update_lesson`, the Sample Class); an unfiled lesson has no strand. `rename` keeps the id and takes along lessons an older build filed under the old name without a link.
- `StrandRecordsPass` runs once at launch, behind `UserDefaultsKeys.strandRecordsDone`, which a restore and Re-download clear. It makes strands (places from the key-value order, Ungrouped's slot left free), links lessons, turns key-value picks into `StrandPick` records, Up next's Not a lesson marks into `isTeacherNote`, and a non-Parsha lesson's `parshaKey` into a `ParshaConnection`. It only adds; it never deletes or overwrites; key-value keys are never removed. Tested on an in-memory notebook: twice, a later run, and a second device's run folded by the dedup.
- Notes for you (`isTeacherNote`, `CDLesson.isGivable`): left out of Up next (loader and engine), the record, give and schedule pickers, the Class Grid and Three Years, progress counts and readiness, ReadyForNext, the curriculum map, the Groups ladder, LibraryChecks, and MCP `record_presentation` / `schedule_presentation` (refused in plain words). `find_lessons` marks them "(note for you)"; `update_lesson` takes `is_teacher_note`. `TeacherNoteMark` writes the flag, then, after the save, keeps the ledger's mark in step for older builds.
- Up next's key-value ledger (`UpNextLedger`, prefix `UpNext.`): `strands.<child>` moved to `StrandPick` records (read first, the keys still written and read as the fallback); `notALesson` moved to `Lesson.isTeacherNote` (still read alongside, kept in step); `bigGroup` is no longer read (keys left). Not moved: `notReady.<child>`, `notToday.<day>`, `written.<day>`, `held`, `postponed`, `notGiven`, `returned`, `resting`, `countsAs`. The per-subject modes stay in `UpNextSettingsStore`; `Strand.upNextModeRaw` is stored but nothing writes or reads it yet, so the subject's mode always applies.
- Strand order: an area's sub-areas run in their strands' places (`StrandService+Order`, `FilterOrderStore.savedSequenceOrder`); every name the key-value order holds that isn't a strand (Ungrouped, an older build's new sub-area) goes back among them at its slot. Every reader passes its context or the snapshot's places (`CurriculumMapInput.strandPlaces`). The three writers (map drag, Class Grid Move Up/Down, `reorder_lessons` `sub_areas`) go through `SubAreaOrder.save`: folded into the whole order (a sub-area the grid doesn't show, such as one holding only notes, keeps its slot), places saved first, key-value copy written only after the save. A strand change from another device reloads the open screens (`Strand` joined `PersistentHistoryProcessor.presentationEntityNames`).
- Whole class for now: a switched strand's next lesson is one card for every child who hasn't had it, picked before other lessons, counted once toward the day's limit; it fills the subject for its children but takes no child's day; an absent child has it another day. Settings › Up next lists each subject's strands with the switch and Set all strands; Not a lesson there writes `isTeacherNote`; Big group OK is gone. `up_next` tags the card "whole class for now".
- MCP `set_strand` (60 tools): a child's current strand, the switch, and `rename_to`, through the app's own paths.
- Backup format 48: the three entities and the two lesson fields; a format-47 backup restores with no strands and leaves a lesson's own; the restore clears the pass's flag.
- Not checked: no screen was looked at (Settings › Up next's strand list, the map and grid after a move); another device's strand change reaching an open screen was tested only as the notification, not between two devices; nothing ran against Danny's notebook. CloudKit: `CD_Strand`, `CD_StrandPick`, `CD_ParshaConnection` and the new `CD_Lesson` fields need the one Debug Development `-InitializeCloudKitSchema` run, then the Production deploy, before a build with schema 26 ships.

### Step 3b: Safe clean-up tools

The tools `Plan - Library clean-up safely.md` needs before any live merge: a census, a compare, a merge with a dry run and an exact undo, and a rehearsal on a copy. They are built and tested on made-up notebooks only; the clean-up itself runs later, batch by batch, on Danny's word.

**As built (2026-12-04; no schema change, schema 26 and backup format 48 stay).**
- **Retired, with no new field.** A merged-away lesson is kept with its id and filed under a reserved sub-area, `Retired (merged)`, in its own area (`LessonRetirement`; its strand is made like any other, through `StrandService.assign`), and its `derivedFromLessonID` names the kept lesson. `derivedFromLessonID` was free to reuse: a merge is refused while another lesson draws on the retired one as its technique, and the retired lesson's own technique link has nothing left to show. Left out by `CDLesson.isGivable` / `givablePredicate` (records, plans, pickers, Up next, Class Grid, progress), the lesson catalog, the library screen's own fetch (`LessonsViewModel.filteredLessons`), MCP lookups by name, Siri, the album-link pickers, the parent-story picker, the parsha lists, the same-name fold, search, Spotlight and the add-a-sequence sheet; still found by id. An old `cosmicdaybook://lesson/<id>` link opens the kept lesson (`NotebookLink`, following a chain of merges). `StrandService.rename` refuses the reserved name both ways. A real `retiredIntoLessonID` attribute would be cleaner in a later schema: the retired lesson could keep its own sub-area and `derivedFromLessonID` its one meaning.
- **Census** (`LibraryCensus`, `Lessons/CleanUp/`): one row per record that points at a lesson, keyed by kind, record id and lesson id, with its children (sorted, upper case), date and state; every lesson's own row (lesson, note for you, retired) and a merged lesson's forwarding row; totals per child and kind; a SHA-256 fingerprint. Kinds: presentations, plans (given, scheduled, Inbox), works and check-ins, notes, year-plan entries, recall checks and what covered them, planning suggestions, Going Out, sample works, lesson files, parsha ties (connections and the legacy key), prerequisite, related, derived-from and parent-story links, resources, stories and their reasons, project templates and weeks, old track steps, Up next's Not ready, held and moved marks, and strand picks. Left out on purpose and listed in every census: a track step's note, the agenda order, a note's plan, sample-work and plan ids, development snapshots, stored next lessons, Up next's plan-keyed marks, `bigGroup`, children no longer in the notebook, and the search indexes.
- **Compare** (`LibraryCensusCompare`): every row before is there after, unchanged or moved to the lesson the merges planned (chains followed), with the same children, date and state; a lesson link that becomes the kept lesson's own, or lands on a link already there, is counted as joined; a merged lesson must be retired and forward; each child's totals must match the planned ones. Problems come back in plain words, up to 60.
- **Merge** (`LessonMergeService`, `LibraryCleanUp.merge`): `plan` is read-only and refuses the same lesson, a missing, retired or note-for-you lesson, a technique link, and an old parsha key with no tie yet. The dry-run report goes child by child, says what the kept lesson already has ("both are kept"), the links dropped, and notes: the album page and main file handed over, and children whose planned year-plan entry on one twin will be marked given at the next launch because they were given the other (`YearPlanEntryRepair`). A real merge needs no unsaved edits, checks each field still holds what the plan read, applies every change to every copy of the record id, writes the undo list, saves once, then moves Up next's marks (deduplicated). A failure rolls back and deletes the undo list.
- **Undo** (`LibraryCleanUp.undo`): reverse order, each change only where the field still holds what the merge wrote (anything changed since is left and listed), deletes the strand the merge made if no lesson uses it, one save, then the ledger. A second run puts back nothing.
- **Rehearsal** (`LibraryRehearsal`): a backup restored records-only (`BackupService.importRecordsOnly`, which reuses the restore's `importEverything`, now internal) into an in-memory store on the notebook's model, with its own ledger seeded from the notebook's marks and a temporary undo folder; merges, compares, undoes all, compares again, and says whether the copy matched the notebook, listing up to 10 differences when it didn't (changes since the backup, or a record a backup can't carry as it is, such as one with no date). A restore doesn't bring back old project plans (skipped since they were deprecated) or track steps (not backed up), so the copy can't try those links; the rehearsal leaves them out of the match and says how many there are, and the real merge still moves them. Checked that no save observer reacts to the copy's store.
- Files: census files and undo lists in the app's own `Documents/Backups/Library clean-up/`, by plain `.json` name only (`LibraryCleanUpFiles`), not beside the backups, whose folder Danny may have chosen elsewhere.
- MCP (65 tools): `library_census`, `compare_census`, `merge_lessons` (dry run by default; a real run needs a backup on this device in the last hour), `undo_merge`, `rehearse_merge` (the backup this session made).
- **Step 3 migration under census:** a notebook laid out the old way (key-value picks and Not a lesson marks, a parsha key outside Parsha), censused, then the pass twice, a second device's pass, the dedup and `mergeTwins`: every record accounted for, the picks now records. Without the pass the same compare reports the change, so the test isn't empty. No bug found in Step 3's files.
- Not checked: nothing ran on Danny's notebook or on a screen; there is no in-app Merge button (MCP only, through the service one would use); about 40 other direct lesson fetches (mostly lookups by id and repairs, where a retired lesson must still resolve) were not each checked, and the Class Grid's "in other areas" count can still count a retired twin's name.

### Step 4: Retire

See The cut. Check commit `e0d675ce4` on main before touching the AI planner.

### Step 5: The library screen (claude.ai Phase 3)

Three columns on the Mac and iPad landscape (Up next + No pages yet + albums › strands; numbered strand list with paperclip and "had 6 · next for 3", arrow keys, Space previews pages, drag reorder; lesson pane pages first with path line and ‹ › stepping, Give button, the rest folded). iPad portrait: list, then the lesson full screen. Pill map only as an Overview button. Chip bar: Has pages / No pages yet / Planned. One word "strand" on screen. MCP `set_strand`; prerequisites in `find_lessons`; Claude can set album page links.

### Step 6: Cultural strands children ask for (claude.ai Phase 5)

A per-subject screen of strands with who asked (the existing mark ready) and a Plan group button; key stories stay whole-class; steps sharing one file (Scientific Classification) show as one presentation. Danny's Up next subject modes are left as they are.

### Step 7: Class Grid by strand (claude.ai Phase 4, class side only)

`students-essentials` had no commits on 2026-12-04, so only the class side: a "by strand" mode (child rows × strand columns, pick a strand from there), and `class_progress` returns that grid as text. Fold Three Years / Children tabs, scope-map dots and Sequence Recap into it. Groups and its ladder stay.

## Questions for Danny

(Collected as the build goes; the report repeats them.)

- ~~Store "teacher note" and "big group OK" on the lesson?~~ Answered 2026-12-04 10:36 PM, see Decisions below.
- Step 1, a change in behavior: attaching a file with the same title as an existing one now replaces it by default (the plan's wording). Before, it refused unless `replace_existing` was passed. OK?
- Step 1: the Up next strip no longer shows lesson cards (since 2026-12-03), so Open pages and the strand place sit on the Lessons list's rows instead. Is that enough, or should the strip itself list the day's pages?
- ~~Step 1: Print tomorrow's pages only in the Up next strip?~~ Danny asked for a print button: now a Today toolbar button and File › Print Tomorrow's Pages (Step 2). It still prints only lessons already planned for the next school day.
- Step 2: the near-duplicate and strand-name checks are deliberately cautious (they skip "Part A / Part B", "Level 1 / Level 2" and plain plurals). Too quiet, or too noisy once you see the real list?
- Step 2: Parsha lessons repeat names by design and the new same-name check has no Parsha exception (as asked); any weekly Parsha lessons filed in different strands under one name will show. Fine until Parsha leaves the library?
- Step 3: a Whole class for now card is planned before any other lesson that day, so a small-group lesson can't take the subject from some of its children first. It is offered only while one of its children is due in the subject, so the rotation window spaces the class's lessons as it spaces each child's. Is that the rhythm you want, or should a whole-class strand come every school day?
- Step 3: the switch does nothing in a subject set to "Whole class" (recorded, not planned), and a History strand fills Geography. OK?
- Step 3: a strand with no lessons left (all moved away) stays as a record, so its place and any child's pick survive. Fine, or should empty strands go?
- Step 3: an older build (a device not yet updated) still reorders only the key-value copy, which the new build ignores once strands exist, and a sub-area an older build makes has no strand until a lesson in it is next edited (it may then land after the area's other strands). Fine while every device updates together?
- Step 3: a few places still show a note-for-you lesson's name where they list names already chosen (the add-a-sequence sheet, `mark_ready` / `set_target` echoes, a meeting's next-lesson name). They don't record or plan it. Worth closing?
- Step 3: `set_strand` writes the key-value copy of a child's pick before the save, the same order as Today's strand picker; a failed save leaves that copy changed for older builds only. OK?
- Step 3b: merging is MCP only (`merge_lessons`), with no Merge button in the app; the clean-up runs by chat. Fine, or do you want one in the library?
- Step 3b: a merged-away lesson is kept under a hidden sub-area, "Retired (merged)", rather than a new field (no second schema change in this build). Fine until a later schema can add a proper field?
- Step 3b: a child with a planned year-plan entry on one twin who was given the other twin has that entry marked given at the next launch after the merge (the existing repair). The dry run names these children. OK, or should the merge leave such entries planned?
- Step 3b: Up next marks of children no longer in the notebook are neither counted nor moved by a merge. Fine?

## Decisions (Danny, 2026-12-04 10:36 PM)

1. **Notes for you, not lessons.** Teacher notes and introductions ("Initial Notes", "Final Notes", "Notes on Experiments", …) are never part of any child's record, but Danny must be able to read them. Schema 26 gives a lesson a kind "note for you, not a lesson" (`isTeacherNote`). Design: board 7 of the mockups. Area-level notes ("Introduction and notes") at the top of each album in the left column; strand notes pinned above the numbered lessons under "Read first · not part of any record", with no number, no had-count and no Give button; a reader pane with Print and Open album page; an optional "Read first: <note>" link above a lesson's pages in that strand. Up next, the Class Grid, progress counts, records and the record pickers never include notes. The Up next ledger's existing "Not a lesson" marks migrate onto this flag.
2. **Whole class for now, not "big group OK".** The class is new and behind on introductory lessons, so lessons normally given to small groups go to the whole class. Instead of a per-lesson mark: a **per-strand** switch "Small groups / Whole class for now", stored on the Strand record, with a "Set all strands" shortcut per subject (board 8, updated 2026-12-04; Danny approved boards 7 and 8 at 10:41 PM). A whole-class-for-now strand's next lesson IS planned by Up next as ONE card for every child who hasn't had it, counts ONCE toward the daily limit, and fills every child's slot in that subject for the day. Absent children carry to the next day; records stay per child, so switching back to small groups is safe. A recording shortcut, if any, says "Everyone had it" then exceptions, absences from attendance; the Given-sheet design belongs to the giving-and-tracking work, so this build keeps the data compatible and builds no second sheet. The per-lesson big-group mark is retired (existing marks are left in the ledger and ignored, harmlessly). This is separate from the existing subject mode "Whole class" (Biology/Geography: recorded, not planned), which stays as Danny set it.
3. **Album clean-up list first.** Danny reads the album clean-up list before any renames. No live data is touched by this build.

## Album order (Danny, 2026-12-04)

"Use my albums to confirm lesson order": the library check (step 2) gains "lessons whose strand order differs from their album page order" (lessons with an album link only). A read-only comparison of the live library against the albums is shown to Danny before any reorder; reorders happen only by chat with his OK.

## Progress

- [x] Branch `library-essentials` from `today-one-list`, main merged in
- [x] Step 1: pages where you teach, Print (a27315581 onward; iOS, Assistant and Mac builds, 162 targeted tests in 20 suites pass; the print UI and the side panel weren't tried on a device; not pushed)
- [x] Step 2: library checks, find_lessons prerequisites (checks, prerequisites and the always-there print button built and tested 2026-12-04; strand rename carry-over moved into Step 3, where strand ids make it hold)
- [x] Step 3: strands as real records (schema 26, backup 48; ca9b2d958, 61dd39f0c and the take-back fix after them; 938 targeted tests in 161 suites pass on the last commit (backup, migration, strands, order, Class Grid, map, MCP, Up next); iOS, Assistant and Mac builds clean; no screen looked at; CloudKit Development schema run and Production deploy still to do)
- [ ] Step 3 review fixes (cold review 2026-12-04): rename only takes lessons still filed under the strand; rename refuses a name that exists as lesson text; strand twins folded after every import; one set of picks per child and subject after import and restore; an empty or renamed pick falls back
- [x] Step 3b: safe clean-up tools (`library_census`, compare, rehearsal on a copy from a backup, `merge_lessons` with undo list and link forwarding) and a census-before-and-after test of the Step 3 migration (2026-12-04, 832f2a633 to 9899503cd and this plan update; no schema change; 115 targeted tests in 20 suites pass on the iOS simulator; no Mac build, and the Assistant compiles none of the changed files; `merge_lessons` for real only tested through the service, not the tool; nothing run on the real notebook or a screen)
- [ ] Step 4: retire pages slot, album matcher, AI planner, Parsha in the library
- [ ] Step 5: library screen
- [ ] Step 6: cultural strands children ask for
- [ ] Step 7: Class Grid by strand
- [ ] Full suites, push, report
