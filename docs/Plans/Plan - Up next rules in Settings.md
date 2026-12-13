# Up next rules in Settings

> **Working on it.**
> In short: Settings › Up next › How it plans shows the planner's rules as seven plain steps with their numbers and switches, an Exceptions page (type or say one, or build it), "When should this start?" with a Try it preview, and a Why line on each Up next lesson; with every setting at its standard value the planner plans exactly as before.

This file is the handoff: a fresh session reads it and continues from the first unticked box in Progress.

Danny said "build it" on 2026-12-12, 10:31 PM ET. Mockups: https://claude.ai/artifact/9ityi9jMpoA54m6pRDjPcQ (Main = Mac How it plans, MacExceptions, Mini, MiniExceptions, MiniGroups). Designed for the iPad mini first, the Mac second, Garden look.

## Base and rules

- Branch `up-next-rules-settings` off main 1239cf6ba (after giving-lesson-flow merged), in `.claude/worktrees/up-next-rules-settings`. No merge to main, no TestFlight, no Debug build on the real notebook.
- Compile checks and targeted tests only, one at a time through `Scripts/locked_xcodebuild.sh`; the shared pass later runs the full suite and both builds.
- No Core Data or CloudKit schema change.

## The proof: standard settings plan exactly as before

`Cosmic Daybook Tests/Planning/UpNextParityScenarios.swift` makes 300 seeded classes (children, adolescents, strands, history, plans, absences, away halves, not ready, present again, pairs, holds, whole-class strands, prerequisites). The engine files at main 1239cf6ba were compiled with that file outside the app (`swiftc -D UPNEXT_PARITY_HARNESS`) and each class's whole result (today, preview, grid, flags) fingerprinted into `UpNextParityGolden.swift`. `UpNextParityTests` checks the planner on this branch gives the same 300 fingerprints. The existing Up next suites, unedited, are the rest of the proof (timing, running list, half-day check).

Where the brief's default and today's code differ, today's code wins, so every new rule is a no-op at its standard value:

| Setting (step) | Code it drives | Standard value = today |
|---|---|---|
| Lesson length (1) | the ledger's standing length (`UpNextLedger.setStandardLength`), as Settings › Schedules sets | 30 min, one value, two places to set it |
| Day start, last start (1) | `UpNextLedger.dayTimes`, read only here, link to Schedules | as saved |
| Who goes first order (2) | `UpNextPlanner.leads` | Longest without a lesson, then a strand untouched, then name |
| A strand untouched for N school days (2) | `leads`, `choose` (`week`) | 5 school days, read as 7 calendar days (N × 7 ⁄ 5), as `week` was |
| Lessons she'll miss, Keep a strand moving, Variety (2) | new lead rules in `leads` | **off** (no such lead rule today; the mockup shows them on) |
| No child more than N school days without a lesson (2) | a first key in `leads` | 2, on: a no-op while Longest is first (it orders the same way) |
| No strand waits more than N weeks (2) | `choose`: such a strand wins her pick | 2 weeks, **off** (on, it changes some picks) |
| Practice before the next lesson, stale after N days (3) | loader's `stalePractice`, `addReadyChecks` | on, 7 days |
| Prerequisites (3) | `hasPrerequisites` | on |
| Best group size from N (4) | `groupScore` | 3 (today 3, 4 and 5 score alike, so the range runs from N up to the largest group) |
| Largest group, hold a lone child (4) | existing keys | 5, 2 |
| Big subjects one group when this share is due (4) | `bigGroupsDue` | half |
| One per half day (5) | `UpNextTiming` | on |
| Second lesson only in another subject (5) | `isCovered` | on |
| Warn when I put two in one half (5) | `UpNextHalfDayCheck` callers | on |
| Absent wait, ask after not ready (6) | existing keys | 2, 2 |
| Not-ready group waits N days (6) | `groupWaitsDays` (engine and Not ready action) | 2 |
| Adolescent subjects (7) | `adolescentSubjects` | Math, Geometry |
| Adolescent default time (7) | `UpNextClassDay.addAdolescentTurn` | Tue, Thu 10:15, 45 min |

## Storage (no schema change)

| What | Where | Why there |
|---|---|---|
| The four old numbers and each subject's mode | their own iCloud key-value keys, as now | older builds read them |
| Every new setting | one JSON value at `UpNext.rules` (iCloud key-value, `SyncedPreferencesStore`); missing keys read their standard value (`decodeIfPresent`) | synced on every device, backward compatible both ways |
| When a change starts | `UpNext.rulesSchedule`: the settings before a "Going forward" change with the day it starts, and a "Tomorrow only" day with its settings | resolved per day by `UpNextSettingsStore.settings(for:)`, the only reader |
| Exceptions | Up next marks (`CDUpNextMark`) under `UpNext.exceptions`, one entry each, like the pairs | synced, backed up, no new entity |
| Old keep together / apart pairs | still read; shown on the Exceptions page as "keep with" / "keep apart"; a new one is written as an exception | nothing lost, `keep_together` keeps working |

## Steps

1. Settings struct and resolver: `UpNextSettings` gains the new fields with defaults and a hand-written decoder; `UpNextSettingsStore` reads `UpNext.rules` and resolves per day; every reader goes through it.
2. Planner reads every setting (table above); parity test and the Up next suites pass.
3. Exceptions: model, ledger entries, the loader turns them into the planner's inputs (unavailable → absent or away, pause → resting, apart/with → pairs, two in a half → the timing rule and `assignHalves`); ended ones listed 30 days with Turn back on; MCP tool `up_next_exceptions` (list, add, remove; marks "from your note").
4. How it plans page (seven steps, changed · reset tags, Back to standard), Subjects and strands sub-page (the old modes and strand switches), Not a lesson sub-page, Exceptions page replacing Pairs.
5. When should this start? (Today, Tomorrow only, Going forward) and Try it (the next school day with old and new settings: lessons, children missing out, what moves) and Undo.
6. Why line on each Up next lesson: a `why` on `UpNextPick`, shown on the lesson sheet.
7. Type or say an exception: Foundation Models guided generation into the exception form, the app matches names, editable chips, nothing saved until Add; the builder when Apple Intelligence is off or unsure.
8. Docs (CLAUDE.md tool count, the Up next plan's rules), compile iOS + Mac, targeted tests, push.

## Cut

Nothing obvious goes: the Pairs section of Settings folds into Exceptions, and the four steppers move into the seven steps.

## Progress

- [x] Parity fingerprints (a4ee8c927)
- [x] 1 Settings struct and resolver (d9e830633)
- [x] 2 Planner reads the settings (d9e830633)
- [x] 3 Exceptions and MCP tool (0dad2b895)
- [x] 4 Pages (a18e09b3b, 4ecddb8d1)
- [x] 5 When should this start + Try it (a18e09b3b)
- [x] 6 Why line (a18e09b3b)
- [x] 7 Type or say (a18e09b3b)
- [x] 8 Docs, compile, tests, push: iOS and Mac compile; 288 tests in 44 suites (every Up next and Settings suite, parity, MCP registry) pass on the iOS simulator
- [ ] Shared pass: merge, whole suite, both builds (another thread)
- [ ] Seen on screen: none of the four pages, the type-or-say box with Apple Intelligence on, or the Why line has been looked at on an iPad mini or the Mac yet
