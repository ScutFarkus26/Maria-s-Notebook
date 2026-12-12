# Up next: an automatic lesson rotation (trial)

> **Working on it.** (started 2026-11-28 on branch `up-next-line`; on main from 2026-11-30, still a trial)
> In short: an "Up next" line on Today that picks each school day's lessons by itself, rotating each upper elementary child through Math, Geometry, Language, Biology and Geography, so Danny stops dragging cards onto the week calendar. A TRIAL: nothing is removed.

Status checklist at the bottom. This file is the handoff: a fresh session reads it and continues from the first unticked box.

Design docs (claude.ai, Danny's): trial plan https://claude.ai/artifact/MPQuVXjcXiEfpoEXNpewiN, mockups https://claude.ai/artifact/2zB7KSBB35n2yudN5AhpJK, current strands https://claude.ai/artifact/6Bb9qm3DYWbM7gZtppqgFD. While this is built, Claude runs the same rules by hand each school morning through the MCP tools, so the rules get tested on real days first.

## Why

The Lessons & Work week calendar is manual: Ready for next already puts the next lesson in the Inbox, but Danny then drags each card to a day, balances halves, moves the week forward, and planned lessons go stale (19 never recorded in Nov 12-13 and 23-25). He wants a system where "lessons just get added to a rotation".

## The cut (CLAUDE.md: no new feature without a cut)

Nothing is removed during the trial (Danny, 2026-11-28: "give me a week or two before removing code"). Cut candidates afterwards, each only with Danny's OK: the week calendar's drag/drop, AM/PM balance, Move All Forward and Clear All (~5,000 lines in `Presentations/Planning/` and `Planning/*Drop*`); the Inbox's Ready/Brewing tabs; the Year Plan's promote-to-calendar step; the Groups page folded into Up next.

## Rules (Danny's decisions, 2026-11-28)

- Children: the 18 upper elementary (roster level upper). Adolescents are out (separate system later).
- Subjects: Math, Geometry, Language, Biology, Geography. A History lesson fills a Geography or Biology slot.
- Goal: one lesson per child per school day; each child gets each subject once over the **last 5 school days** (not Mon-Fri; short weeks).
  - *2026-12-11: the five-day window is gone (Danny: "There should not be a rule that makes a student wait 5 days automatically for the next lesson in a strand"). Still one lesson per child a day; a strand offers its next lesson as soon as the one before is given, and every lesson marked ready is in line, in name order. Branch `no-rotation-wait`.*
- **Strands, not album order.** Each child has a current strand (sequence) per subject; her next lesson is the next one in it she hasn't had. Danny picks her next strand by hand when she finishes one; the app never picks. Lessons that are teacher notes ("Initial Notes", "Practical Considerations...") are marked not-a-lesson and skipped.
- **Pick lessons, not children**: choose the day's lessons that cover the most children due in that subject, so groups hold.
- Groups up to 5; more ready -> split across days; per-lesson **Big group OK** (early Geography/Biology) -> everyone ready together. Danny's groups are social: keep a group together across a strand; only SUGGEST splits/regroupings/time changes as a line on the card, never regroup by itself.
- Lone child with others 1-2 school days behind on that lesson -> hold her, max 2 school days.
- ~~Daily limit (setting, default 6), counting Danny's adolescent lessons that day~~ Removed 2026-12-11 (Danny: "remove the limit. time should be the only limit."): the day holds what fits between its start and clean-up on the running list; the morning write adds only those, longest wait first, and the rest come up the next school day.
- Times: morning/afternoon half (DayHalfPlanner), avoiding co-teacher blocks (Schedules) and never one child twice in a half.
- **Targets**: a lesson with a target date ("aim for") goes first that day, counts toward the children's subject; the rest of the week re-plans around it. During the trial any future-dated planned presentation counts as a target, so dragging still works.
- Only TODAY's picks are written to the calendar, as ordinary planned presentations (`PresentationPlanner`), so the record, Assistant and 3:45 check keep working. The rest of the week is a computed preview, never stored.
- Missing child (absent, not ready, with a co-teacher): big share of the group (1 of 2, 2 of 3, 2 of 4) -> move the whole group a day; 1 of 4+ with others close behind -> give it without her, she joins the next group; move at most once, then it goes ahead; no group coming -> flag one-on-one.
- After a lesson (present-a-lesson sheet), per child: **Practice** / **Follow-up** (makes the work item) / **Nothing** / **Not ready**. The next lesson in the strand joins her line immediately (no practice gate); the practice shows as "check first" on that next lesson (reuse `WorkToShowFirst`).
- **Given** one tap on the card. **Not ready**: off this lesson, practice stays open, first in line for it tomorrow; twice on one lesson -> flag with choices (try again, re-present the last lesson, rest the subject a week). **Not today**: skip a child deep in work, not counted as not ready.
- Unrecorded plans from earlier days: ask "Given or not?" next morning. NEVER close, discard or auto-record a planned lesson (Danny, 2026-11-27).
- Year plan follows reality: when a lesson is given or a child marked not ready, that strand's later year-plan targets re-date themselves, only ever later. The picker ignores the year plan during the trial.
- Book reports and research stay in Work, not in the line.

## Changes after the first try (Danny, 2026-11-30)

- **Pick a strand** hides strands she has finished (every lesson in it on her record) and greys, below the others, a strand she hasn't started whose first lesson lists a prerequisite in another strand she hasn't had: "Needs Fractions first" (`UpNextStrandOptions.swift`). The app keeps prerequisites only per lesson (`CDLesson.prerequisiteLessonIDs`), so a strand's are its first lesson's. Retired sub-areas have no flag of their own; mark their lessons Not a lesson.
- **Only the Mac adds picks.** Two devices opening Today before iCloud caught up would each add the same picks, so the morning write and top-ups run on the Mac only (`UpNextWriter.writesOnThisDevice`). iPhone and iPad show what is on the calendar, save answers and strand picks for the Mac's next look, and say "Today's picks are added on your Mac. Open Cosmic Daybook there." until it has written.

### Subject modes

Each subject has a mode, set in Settings › Up next (iCloud key-value storage, `UpNext.mode.<subject>`; no schema):

- **In order** (Math, Geometry by default): the rules above, from each child's current strand.
- **Whole class** (Biology, Geography by default; History follows the subject it fills): given to the class or big groups and just recorded. Up next never picks one; one on the calendar shows on Today but takes no place in the daily limit and no child's turn that day (adolescent lessons still count toward the limit). No "Pick strand" for these subjects; the week grid shows "Whole class" until one is given.
- **When ready** (Language by default): no fixed order. A lesson is ready for a child when an open plan of it with no day, an **Inbox plan**, names her. That is what Add to Inbox already makes (a meeting, a child's page, the checklist), and what Up next's **Mark ready** (on Today and from the week grid) and MCP `mark_ready` make (`UpNextReadyWriter`). A child with something ready is due in the subject by the same five-school-day rotation and takes turns with Math and Geometry; children ready for the same lesson are grouped (up to the largest group). Nothing ready: the subject is skipped for her, with no prompt ("Nothing ready" in the grid). There is no hold for a lone child and no one-on-one flag, since there is no order to be behind in.

Why Inbox plans: they are already "planned, no date yet", every Inbox screen shows and edits them, they sync, they're in backups, and the morning write turns one into today's plan, so no new storage and no schema change. The morning write now brings any Inbox plan of a picked lesson along for the children it picked (`PresentationGroupMove`, so their notes and year-plan entries follow): an Inbox plan holding only picked children becomes today's plan, and anyone else on one stays ready there. This applies in every mode, so a next lesson already waiting in the Inbox isn't left there twice.

## Views (see mockups)

1. Today › **Up next**: banners (unrecorded plans, subjects with no strand), morning/afternoon cards (subject chip, Target / Big group tags, children with "check first", suggestion lines, Given / Not ready / Not today), rest-of-week preview row with "first in line tomorrow".
   Since 2026-12-03 (plan [One lesson list on Today](<Plan - One lesson list on Today.md>)) the cards are gone: each pick is drawn on its lesson's row in Today's Lessons list (chip, tags, strand place, check first, suggestion lines, Given / Not ready / Not today in the row's menu), and Up next is a strip above it: the summary and its buttons, "Given or not?" for earlier days' unrecorded plans (inline, first three), the day check (over the limit, double-booked children, Schedules clashes), picks not on the calendar, the other notices, and the rest-of-week preview.
2. **Week grid**: child x subject over the last 5 school days: given, today, preview day, not recorded, pick strand (tap to pick).
3. **Record sheet** additions: the four per-child choices and the "next in strand" line.
4. **Plan a lesson**: lesson, children, aim-for day, counts-as (Geography/Biology for History), preview of what moves.
5. Settings: limit per day, largest group, wait for group (2), postpones (1), not-ready flag (2), Big group OK per lesson.
6. MCP: `up_next` read (today + preview + grid) and set_target, so Claude's mornings use the same engine.

## Architecture

No Core Data schema change. Everything the notebook already records is read from it; what only the trial needs is kept in iCloud key-value storage.

- **Engine** (`Planning/Services/UpNextEngine.swift`, `UpNextPlanner+Rules.swift`, `UpNextPlanner+Grid.swift`, values in `UpNextModels.swift`): pure, `nonisolated`, no Core Data. Takes an `UpNextInput` (children, strands in order, the record as days given, the plans on the calendar, absences and co-teacher halves, the trial's marks, settings) and returns today's picks, the rest-of-week preview, the week grid, subjects with no strand and flags. Each preview day treats the days before it as given, so the preview follows on from today. Tests: `UpNextEngineTests`, `UpNextEngineDayTests` (fixture `Cosmic Daybook Tests/Support/UpNextFixture.swift`).
- **Loader** (`UpNextLoader.swift`): the upper elementary roster (`CDStudent.level == .upper`, enrolled, test students hidden); the five subjects' strands from `LessonSequenceOrder` (the same sub-area order as `buildNextLessonCache`), History as Biology or Geography strands; the record from `PresentationRecordIndex`; open and given `CDLessonAssignment`s from the first past school day through the preview; absences, early pickups, co-teacher groups and the guide's turns from `AwayTimes.days`; school days from `SchoolDayChecker`; adolescent-only lessons each day for the limit.
- **Ledger** (`UpNextLedger.swift`): `UpNext.` keys in `SyncedPreferencesStore` (prefix registered in `syncedKeyPrefixes`), shaped like `DepartureSkipLedger`: strand picks per child, Big group OK and Not a lesson per lesson, Not ready marks as dated facts, Not today per day, holds and moves as dated facts, the plans written each day, "not given" answers, what a target counts as. Settings (`UpNextSettingsStore.swift`) sit under the same prefix.
- **Writer** (`UpNextWriter.swift`): once per school day, today's new picks become ordinary planned presentations (`PresentationFactory.makeDraft` + `schedule(for:)` in the pick's half via `DayHalfPlanner.slot`, then `YearPlanPromotionService.promoteMatchingEntries` and `PracticeCheckInTiming.followPlannedLessons`, as `schedule_presentation` does). It only adds; it reuses a plan already on today for the same lesson and children, and brings forward one Danny answered "not given" for exactly the same children.
- **Today** (`Planning/UpNext/`): `UpNextTodayModel` (owned by `TodayViewModel`, refreshed from its reload behind a `ManagedObjectChangeFlag`) turns the engine's result into cards, banners and preview tiles and does the morning write; +Actions has Given (record sheet → `PresentationRecorder` + `PresentationSessionCommit`), Not ready and Not today; +Planning has strands, the unrecorded answers and Plan a lesson. Views: `UpNextSectionView` (the `.upNext` Today strip, first on the phone and in the Mac's left column), `UpNextStripParts` (chip, tag, preview row), `UpNextGivenOrNot` (the inline unrecorded list), `UpNextDayCheck` (the day check's lines), `UpNextRecordSheet` (with the take-off sheet; both open from `TodayView`), `UpNextWeekGridView` (with the strand picker), `UpNextPlanLessonSheet`, `UpNextSettingsView`. `UpNextYearPlanFollow` re-dates later year-plan targets; `UpNextTargetWriter` is Plan a lesson's write, shared with MCP. Tests: `UpNextTodayModelTests` (+Rows, +Given, +Strip), `UpNextDayCheckTests`, `UpNextWriterTests`, `UpNextLedgerTests`, `TodayOneListPictureTests`.
- **MCP** (`MCPNotebookTools+UpNext.swift`): `up_next` (read only) and `set_target` (write).

## Defaults taken

Where the plan left a choice open, the reading closest to Danny's words in Rules:

- **Storage without a schema change.** Strand picks, Big group OK, Not a lesson, Not ready, Not today, holds, moves, written plans and counts-as live in iCloud key-value storage (`UpNext.` keys), not Core Data, so the trial needs no schema change or CloudKit deploy. They are not in backups; if the trial stays, they move to Core Data with Danny's OK.
- **Current strand.** Danny's pick when he has made one (he can keep two in Math or Language, as the "Current strands" doc allows); otherwise the strand of her latest recorded lesson in that subject this school year, if it has lessons left (the same rule the "Current strands" draft used). A finished strand, or none, shows "Pick strand"; the app never picks the next strand. History is never inferred: it becomes a Biology or Geography strand only when Danny picks it.
- **A given History lesson** counts as Biology when History is her Biology strand, else Geography. A History target counts as whatever Plan a lesson says (Geography if nothing is set).
- **"1–2 school days behind"** is read as one or two lessons behind in the same strand.
- **Ranking.** Lessons covering a child marked Not ready on it go first, then lessons covering children who had no lesson on the last school day (yesterday's leftovers, "first in line"), then the most children, then the longest wait.
- **A big share missing** is half or more of the group (1 of 2, 2 of 3, 2 of 4). Absent counts as missing; Not today only takes her out of today's line (it is not "not ready" and doesn't move her group); a co-teacher group only moves the lesson to the other half.
- **Once a day, plus a top-up.** Today's picks are written the first time Up next opens on a school day; after that today shows what the calendar holds, so a Not ready or Not today never refills the slot. The one exception: when Danny answers Given or not? (Were they given? before 2026-12-03) or picks a strand, today is planned once more for the children that frees; nobody already on today's line, and nobody he took off it, gets a second lesson. The rest of the week is only ever a preview.
- **Unrecorded plans.** A child with an earlier plan never recorded waits in that subject until Danny answers Given or Not given. Not given leaves the plan exactly where it is (it is never moved, closed or discarded) and the lesson goes back in the line, so it can be planned again as a new plan. Given records it on its planned day. Nothing is recorded without Danny's tap.
- **Preview** covers the next four weekdays; days without school show as such.
- **Whose plan a button may change.** Not ready and Not today take a child off a plan only when Up next wrote it that morning. On a plan Danny made (a target), the mark is kept and his plan stays exactly as it was ("Your plan stays on the calendar"). An Up next plan left with nobody goes back to the Inbox, unscheduled, not discarded; the ledger remembers it as Up next's own, and the next morning's write brings that same plan back rather than making a second one. A draft Danny made is never picked up.
- **Given** opens the record sheet (Practice / Follow-up / Nothing / Not ready per child, Practice by default). Done records it for everyone on the plan but the Not ready children through `PresentationRecorder` (the presentation sheet's Record), then applies the choices through `PresentationSessionCommit` (Practice and Follow-up make the work and mark her ready for the next lesson too; Nothing is ready for next); if the choices can't be saved the recording is undone. On Up next's own plan a Not ready child is taken off before it is recorded; on Danny's plan the recorder keeps her on a plan of her own, as the presentation sheet does.
- **Not ready twice** asks with three buttons: Try again (her marks on the lesson are cleared), Give the lesson before (planned for her on the next school day, as a target), Rest the subject a week (no lesson in it, and no "Pick strand", for five school days).
- **Year plan follows** (`UpNextYearPlanFollow`): after Given or Not ready, the child's later planned targets in that sequence move to no earlier than the day plus each one's own spacing in school days, and never earlier than they were. Not ready also moves the lesson's own due target to the next school day. Nothing is promoted, skipped or removed.
- **Where it shows.** Up next sits above the lessons on Today (top of the Mac's left column), only when Today shows today and school is in, and never in the Sample Class (the trial's marks are app-wide). Settings are a card in Settings › School year ("Up next (trial)"), synced through iCloud key-value storage.
- **MCP `up_next` only reads.** The morning write stays with the app, so a Claude read early in the day can't write the day before Danny opens it.

## Status

- [x] 1. Read the code; fill in Architecture; list any schema change and ask Danny before making it (none needed: see Defaults taken)
- [x] 2. Engine + tests (rotation, lessons-not-children, groups, hold, limit, targets, missing-child rules, last-5-school-days)
- [x] 3. Up next on Today + morning write of today's picks
- [x] 4. Record sheet choices, Given / Not ready / Not today
- [x] 5. Week grid + strand picking
- [x] 6. Plan a lesson (targets) + year plan re-dating
- [x] 7. Settings + MCP tools
- [ ] 8. Full test run, branch pushed, Danny reviews; TestFlight only when Danny says (full suite 5,159 passed and branch pushed 2026-11-29; waiting on Danny's review)
- [x] 9. Pick a strand: finished strands hidden, prerequisites greyed (bb1e21972; TestFlight 300000000050, 2026-11-30)
- [x] 10. Only the Mac adds picks (be70cfce9)
- [x] 11. Subject modes: In order / Whole class / When ready, Mark ready, `mark_ready` over MCP
- [x] 12. On main and TestFlight 300000000051 with 10 and 11 together (Danny, 2026-11-30; full suite 5,176 passed)
