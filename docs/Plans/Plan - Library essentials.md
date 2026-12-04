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

### Step 2: Library checks (claude.ai Phase 2, app part)

- `data_checks` gains library checks, also on its Settings screen: same name in two strands, near-duplicate names, placeholder names ("unnamed in the album"), strand names one letter apart, upcoming Up next lessons with no pages.
- `find_lessons` prints prerequisites.
- The safe clean-up tools (Danny, 2026-12-04; design in `Plan - Library clean-up safely.md`): read-only `library_census` and `merge_lessons` (dry run, every reference re-pointed, retire not delete, undo list, forwarding of old lesson links). Built after step 3 so they cover strand records too.
- Renaming a strand carries over its order and children's current Up next strand.

### Step 3: Strands as real records (schema 26)

- New `Strand` entity (`CDStrand`): `id`, `name`, `area`, `orderIndex`, `upNextModeRaw` (optional: nil = the subject's setting), `needsStrandID` (optional "needs strand X first"), `modifiedAt`. Private store. Ids are stable from normalized area + name, so two devices migrating before sync make the same strand, and a dedup pass merges any twins.
- `Lesson.strandID` (String). Lessons keep their `area` / `sequence` text, written alongside the strand link, so the many readers of those fields keep working.
- Children's current Up next strand and strand order move from iCloud key-value settings into the notebook (`StrandPick` records, or fields on the child: decided in the step's commit), so they sync and are backed up. The old keys are read as a fallback and never deleted.
- Planned in the same schema change (question still open with Danny; drop before merge if he says no): per-lesson `isTeacherNote` ("teacher note, not a lesson") and `bigGroupOK`, moved from `UpNextLedger`.
- **Parsha connections** (Danny approved in the Judaic add-on design thread, 2026-12-03 10:46 PM): a `ParshaConnection` entity (`CDParshaConnection`) linking one lesson to one parsha or chag, so a lesson can have many. Fields: `id`, `lesson` (to-one, inverse to-many `parshaConnections` on Lesson, nullify on delete), `key` (a `HebrewParshaService` parsha key, or a chag key like "chanukah", "pesach"), `kind` ("parsha" or "chag"), `note` (optional: how to apply the lesson that week), `createdAt`. Private store, all optional or defaulted. Migration: a lesson that is not itself a Parsha lesson (area / sequence not "Parsha") but has a `parshaKey` gets a connection for that key; `parshaKey` stays in the model. Backup, census and (if cheap) Sample Class include it. No screens (the add-on comes later: mockups https://claude.ai/artifact/NJP3qxUARV365ZwhoFGMev). If it risks the library build, it's left out and reported.
- Migration builds strands from today's area / sub-area text. A test runs it on a copy, never the real notebook. Sample Class seeder and backup / restore keep working.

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

## Decisions (Danny, 2026-12-04 10:36 PM)

1. **Notes for you, not lessons.** Teacher notes and introductions ("Initial Notes", "Final Notes", "Notes on Experiments", …) are never part of any child's record, but Danny must be able to read them. Schema 26 gives a lesson a kind "note for you, not a lesson" (`isTeacherNote`). Design: board 7 of the mockups. Area-level notes ("Introduction and notes") at the top of each album in the left column; strand notes pinned above the numbered lessons under "Read first · not part of any record", with no number, no had-count and no Give button; a reader pane with Print and Open album page; an optional "Read first: <note>" link above a lesson's pages in that strand. Up next, the Class Grid, progress counts, records and the record pickers never include notes. The Up next ledger's existing "Not a lesson" marks migrate onto this flag.
2. **Whole class for now, not "big group OK".** The class is new and behind on introductory lessons, so lessons normally given to small groups go to the whole class. Instead of a per-lesson mark: a **per-strand** switch "Small groups / Whole class for now", stored on the Strand record, with a "Set all strands" shortcut per subject (board 8, updated 2026-12-04; Danny approved boards 7 and 8 at 10:41 PM). A whole-class-for-now strand's next lesson IS planned by Up next as ONE card for every child who hasn't had it, counts ONCE toward the daily limit, and fills every child's slot in that subject for the day. Absent children carry to the next day; records stay per child, so switching back to small groups is safe. A recording shortcut, if any, says "Everyone had it" then exceptions, absences from attendance; the Given-sheet design belongs to the giving-and-tracking work, so this build keeps the data compatible and builds no second sheet. The per-lesson big-group mark is retired (existing marks are left in the ledger and ignored, harmlessly). This is separate from the existing subject mode "Whole class" (Biology/Geography: recorded, not planned), which stays as Danny set it.
3. **Album clean-up list first.** Danny reads the album clean-up list before any renames. No live data is touched by this build.

## Album order (Danny, 2026-12-04)

"Use my albums to confirm lesson order": the library check (step 2) gains "lessons whose strand order differs from their album page order" (lessons with an album link only). A read-only comparison of the live library against the albums is shown to Danny before any reorder; reorders happen only by chat with his OK.

## Progress

- [x] Branch `library-essentials` from `today-one-list`, main merged in
- [ ] Step 1: pages where you teach, Print
- [ ] Step 2: library checks, find_lessons prerequisites, strand rename carry-over
- [ ] Step 3: strands as real records (schema 26, backup 48)
- [ ] Step 4: retire pages slot, album matcher, AI planner, Parsha in the library
- [ ] Step 5: library screen
- [ ] Step 6: cultural strands children ask for
- [ ] Step 7: Class Grid by strand
- [ ] Full suites, push, report
