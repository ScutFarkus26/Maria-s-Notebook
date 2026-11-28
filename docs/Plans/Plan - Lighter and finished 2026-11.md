# Lighter and finished 2026-11

> **Done 2026-11-28** (409254283).
> In short: make the app do less work at launch, finish the half-done fixes from the domain-logic and state-layer reviews, remove code nothing uses, clean up attachment files and old worktrees, and keep every feature.

Approved by Danny 2026-11-27 (through the project conversation). Written on main 88301c55f.

## Rules for this run
- **No feature is cut.** Parsha, the Command Bar, Restock/Orders, Meetings, Schedules and the Tide to-do sync all stay.
- No TestFlight upload, no release, no install. Main is pushed once, at the end, when every build and suite passes.
- No schema or backup-format change is expected. If one turns out to be needed, it stops and goes to Danny.
- Plans and reviews are not moved (Danny's standing rule; confirmed 2026-11-27). "Start here.md" gets shorter instead.
- Tests run on the leased iOS simulator only, never with a macOS destination (the Mac test host opens the live notebook). The Assistant runs on the leased iPhone SE with `--os 26.5`.

## Progress
- [x] 1. Launch repairs run once per device · 0e4a41b4b · three one-time repairs (project-session relink, project check-in work typing, retired Reminder links) now run once per device with done flags cleared by restore/Re-download; everything else stays a guard; the Project repairs stay because Work and Claude's tools still read those links
- [x] 2. Deep integrity repairs on a 7-day schedule · 0e4a41b4b · `MigrationRunner.integrityRepairsDue(lastRun:now:)`
- [x] 3. Remove the unused pieces · 0f670666e · SearchField, BorderedSearchField, LibrarySearchField, PDFLibraryEmptyState, StatCard, DatabaseStatsSubsection, DatabaseTotalSummary, StoryGradeAI, PlatformIdiom, ClassCurriculumMapView, ProgressDashboardView, ClassGridScope.showsChild (~190 lines)
- [x] 4. Lesson attachment files · 807da1636 · replace and remove already trashed the old file after the save; a weekly Mac-only sweep (`LessonFileOrphanSweep`) now catches files left by failed moves, quits, lesson merges and Replace restores; Claude's `data_checks` `lesson_files` shows its counts
- [x] 5. Leftover worktrees and branches · done 2026-11-27 · two worktrees and five branches, all already in main; one 5.6 GB build folder moved to the Trash
- [x] 6. Domain logic "Mostly" items · 327cf384c, 409254283 · R7, R9/A11, A4, A5, A6
- [x] 7. State layer items 11–23 (the daily-screen ones) · e3d0af068 · 11–16, 21 and the attendance half of 20; the rest skipped with reasons in the review
- [x] 8. Builds and whole suites · 2026-11-28 · iPhone, Mac, Release and Assistant builds; 5,123 notebook tests in 839 suites; 663 Assistant tests in 93 suites (SE, iOS 26.5); 24 zone tests in 5 suites at GMT-0800
- [x] 9. Docs upkeep · 139b07a50, 9ea8be0dc
- [x] 10. Push main · 2026-11-28

## 1. Launch repairs run once per device
`AppCore/AppBootstrapper.swift` › `runPostLaunchMigrations`, `Services/Migrations/*`, `MigrationRunner`.
- Sort every launch step into **ongoing guard** or **one-time repair**. The test: if sync from an older build, a restore or a live writer can bring the condition back, it is a guard and keeps running. CloudKit duplicates and orphans are guards.
- One-time repairs get a done flag, set only after their save succeeds (the `runLaunchBatch` pattern), and cleared by the after-restore hook (`Backup/BackupService+RestoreAftercare.swift`) when a restore could bring the condition back.
- The domain-logic fills that key on nil and run after a restore (that plan's Decision 19) stay as they are.
- Projects lost its screens on 2026-11-22 but kept its records. `DataCleanupService+ProjectSessionLinks` and `+ProjectWorkContext` go only if no live code (Work, MCP, backup) reads what they maintain.

## 2. Deep integrity repairs weekly
Replace `Int.random(in: 1...10) == 1` with: run when the last successful run is 7 or more days ago (a date in UserDefaults, written after the pass finishes), or never ran. Test the rule as a pure function.

## 3. Remove the unused pieces
From the 2026-11-26 review (not in the repo; only its one-line description): two old search fields, an empty-library view, three Settings stat cards, a story grade type, a platform helper, and two Class Grid shortcuts used only by tests. Each is confirmed unused by `Scripts/periphery-scan.sh` or a search, then removed with tests that exist only for it. Anything not confirmed stays.

## 4. Lesson attachment files
Check that replacing a lesson's attachment (`attach_file_to_lesson` with `replace_existing`, and the in-app replace) deletes the old file after the save succeeds. If files are left behind, fix it and add a cleanup for orphaned attachment files: it never deletes a file any record points to, skips iCloud files not downloaded yet, waits out a file that arrives before its record, runs only in the primary copy of the app and never on a temporary store, and logs how many files and bytes it removed. The live notebook can't be read from here, so the space figure comes from the first run after install.

## 5. Worktrees and branches
Done (see Progress).

## 6. Domain logic "Mostly" items
From `docs/Reviews/Domain logic review 2026-11-20.md` and Phase 10 of `Plan - Domain logic fixes.md`:
- **R7:** screens still reading a child's raw status move onto `isInClass`.
- **R9 / A11:** "last observed" and the two loaders still outside the one "about her" rule move onto it.
- **A4:** time pickers and Claude's date parsing use the classroom time zone (`AppCalendar`), falling back to the device's.
- **A5:** Settings shows and edits the shared front-desk email settings row, not this device's copy.
- **A6:** the Inbox planner shows "check first".

## 7. State layer items 11–23
From `docs/Reviews/State layer review 2026-11-22.md`, only the items that cut redraws or work on daily screens (Today, Students, the Checklist/Class Grid, Presentations): 11, 12, 13, 14, 15, 16, 21, and the attendance-band half of 20. Skipped, with the reason written into the review: 17 (planning assistant and Settings, not daily), 18 and 19 (API hygiene, no redraw), the Checklist half of 20 (M–L, mirrored state needs its own run), 22 (nothing passes arguments yet; no redraw), 23 (needs Instruments first).

## 8. Builds and suites
iPhone, Mac and Assistant builds; the whole notebook suite on the leased iPhone, the whole Assistant suite on the leased SE (iOS 26.5), and the three zone suites with `TEST_RUNNER_TZ=GMT-0800`. Counts compared with 5,078 (notebook, 2026-11-23); any drop is explained by removed tests.

## 9. Docs upkeep
Close Milestone 13 in `docs/Progress.md` (build 049 is installed on the Mac, checked 2026-11-27). Shorten "Start here.md" without moving files. Add the rule "No new feature without a cut: a new feature must replace or remove something" to `Cosmic Daybook/CLAUDE.md`. Mark this plan and the two reviews.

## 10. Push main
`git push origin main` once 8 passes.

## How it runs
Phases 1–2, 3 and 4 are built by background agents in their own worktrees, then 6 and 7; the conductor (this session) merges each onto main in item order, runs 8, and does 9 and 10.
