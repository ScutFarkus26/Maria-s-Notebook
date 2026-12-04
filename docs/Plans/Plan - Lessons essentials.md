# Lessons essentials

> **Working on it.** Steps 1–7 built and checked; step 8 waits on library-essentials (started 2026-12-04 on branch `lessons-essentials`, based on `today-one-list`; not merged)
> In short: one way to record a lesson as given, one Given sheet everywhere, Given on every Today row, an end-of-day sweep that never closes a plan for you, Next up kept undated, a weekly look at who is being missed, and one shared next-lesson rule.

This file is the handoff: a fresh session reads it and continues from the first unticked box in Status.

Design canvas (Danny's, 7 boards): https://claude.ai/artifact/63hu2d6hLDuqhajUrdqYAA. Danny approved building it on 2026-12-03, 11:51 PM ET ("I'd like to start all the coding now and review the 35 plans tomorrow").

## Base

`lessons-essentials` starts at `today-one-list` 6ebaf879c (the one-list Today, not merged). `library-essentials` had only plan commits when this began (no code, no model version), so there was nothing to base on there. `today-one-list` is behind main by the five lean-pass commits (e0d675ce4); merging main is left to whoever merges.

## Rules kept

- Never record, close or delete a planned lesson without a tap (Danny's rule). "Back to Next up" only takes the date off.
- No feature is cut yet (the Up next trial is still running). Only code that is already dead goes.
- The 35 unrecorded plans are not touched: Danny goes through them with Claude in chat.
- Debug builds open the real notebook, so checks are tests, the Sample Class and simulators.

## The cut (CLAUDE.md: look for a cut with every feature)

- `TodayMarkPresented` (used only by its own tests) and `LessonQuickNote.markGiven` (tests only).
- Up next's own record sheet (`UpNextRecordSheet`: Practice / Follow-up / Nothing / Not ready) becomes the one Given sheet.
- "Given or not?" in the Up next strip becomes the end-of-day sweep.
- Stops writing: practice as the default outcome, check-ins made by Given, the group-level practice flags. (Data kept.)
- Bigger cuts (week calendar, year-plan promotion, check-ins, Inbox Ready/Brewing, AI planner, ready-for-next queue: about 21,000 lines, board 5) wait until the Up next trial ends; Danny decides.

## Design

### 1. One recorder (`Presentations/Session/LessonRecorder.swift`)

`LessonRecorder.write` records one planned lesson for the children who had it, with no save; `LessonRecorder.give` wraps it in one transaction, one save and one undo. Every in-app way of saying "given" goes through it.

Each child gets one outcome, in the words the sheet shows:

| Outcome | What is written |
|---|---|
| Had it (default) | the per-child record; ready for the next lesson in the strand |
| Practising | the record, one practice work item (no due date, no steps, no check-in); next lesson queued too |
| Not ready | not recorded; stays planned, on a plan of her own, undated (Next up) |
| Absent | not recorded; stays planned. Pre-filled from that day's attendance |
| + Mastered | the record, then `MasteryMarking.mark` (closes her open work on it as Mastered) |

Then: earlier open practice on the strand answered inline (Still going = seen, Done = closed as Finished, Mastered = mastery mark), the next lesson in the strand queued **undated** for everyone who had it (Next up; not dated from the year plan), and an optional note saved as a quick note ("to fill in"). One save. Undo takes back everything the call wrote.

The after-the-record half is `LessonRecorder.applyOutcomes` (`LessonRecorder+Outcomes.swift`): each child's decision and follow-up row through `CaptureFollowUpPersistence` with no due date and no check-in (Claude's calls alone still ask for `PracticeCheckInTiming`'s check-in, as before), Practising children confirmed ready too, and `queueNextLesson` (the next lesson in the strand on one undated plan, year-plan entries pointed at it, never dated from the year plan). It saves nothing.

Who calls it:

- Today's Given sheet and the sweep: `LessonRecorder.give` (through `UpNextTodayModel.record`, which adds Up next's own marks for children in the line).
- A Ready row's one-click Presented (`PresentationQuickRecord`): `give` with the defaults, so it no longer makes practice from the lesson's rules. Undo is the recorder's one Undo.
- Siri's Mark Lesson Presented: `PresentationRecorder.resolvePlan` and `recordResolved` as before, then `applyOutcomes` with Had it, so the next lesson is queued.
- Claude's `record_presentation`: finds the record its own way (`resolvePlan`, the plan it names, the repeat guard), then `applyOutcomes` inside its own undo scope and one save. A child with no outcome is Had it (except when filing again onto a record already there). `not_ready` / `absent` children are left off the record and stay on their plan; `mastered` is Had it plus `MasteryMarking`. `observation` is optional. Its practice keeps the check-in `PracticeCheckInTiming` gives (`CheckInTiming`, with the lessons recorded in the same call as `recordedNow`), as before; the in-app ways make none, as before. Old words stay as aliases.
- The command bar: `applyOutcomes` with the guide's explicit decisions only (a child with no decision is left as she is).
- The Checklist's selection-bar Mark Presented (today): records the cells as before, then `queueNextLesson` per lesson for the children marked. Its history writer no longer has a mastery branch (nothing reached it but a test); mastery was already `MasteryMarking` only.
- Kept apart on purpose: the presentation window's Record → How It Went (it stays as the window for editing a lesson already given, with its own commit, `PresentationSessionCommit`), and the Checklist's single-cell toggles and "previously presented" (record corrections, not "given today").

### 2. One Given sheet (`Planning/UpNext/GivenSheet.swift`, board 2 and 7)

Replaces `UpNextRecordSheet`. Per child: Had it / Not ready / Absent, a Practising chip (off), a Mastered chip, earlier open practice on the strand with Still going / Done / Mastered. An Everyone row. A Day chip when the plan's day isn't the day it is being recorded for. An optional note. More than eight children: "Everyone had it · 17 here, 1 absent", only the exceptions listed, and "Show all". The pure state is `GivenAnswers` (tested without drawing). Claude's `record_presentation` takes the same words (`had_it`, `practising`, `not_ready`, `absent`, `mastered`); the old ones stay as aliases.

### 3. Given on every Today row

Every lesson not yet given has Given on its row (open and compact), and tapping the row opens the Given sheet; a given row still opens the presentation window to edit it. The "check first" line under a child has Still going / Done / Mastered. The plan and … buttons get a 44 pt tap area on iPhone and iPad.

### 4. End-of-day sweep (`Today/Sweep/`, board 3)

"Before you go: N lessons not answered", opened from a line at the top of Today's lessons and from a `cosmicdaybook://sweep` link the 3:45 chat can give. Every plan dated today or earlier (back 120 days) that wasn't given, grouped by day, no cap. "Given, all had it" (records everyone there that day) or "Given…" when someone was absent (opens the Given sheet set to that day), and "Back to Next up" (takes the date off; never closes or deletes). Replaces Up next's "Given or not?"; a plan already answered "Not given" there counts as answered and stays out.

### 5. Next up stays undated

Up next already writes only today's picks, on the Mac, and its engine already stops at the daily limit counting Danny's own lessons; the day check line already says when the day passes it. New: a Next up list under Today's lessons, every undated plan longest wait first, with "Add to today".

### 6. Weekly look (`Planning/UpNext/UpNextWeeklyLook.swift`, board 4)

In the Up next week grid, not a screen of its own. A "This week / Days since" switch: Days since puts in each cell the school days since that child's last lesson in the subject (green under a week, orange from five, red from ten or none in the days the line keeps). Days since looks back six weeks of school days (`schoolDays(before:)`, one pair of fetches), not the line's own few days, so a child missed for two weeks shows it. Under the grid, two lists answered in one tap through `LessonRecorder.settle`: "Practice older than 3 weeks" (open practice set 21 days or more ago, with Still going / Done / Mastered) and "Mastered?" (open practice on a lesson she has since moved past in its strand, with Not yet / Mastered). Anything answered or touched in the last 7 days stays quiet. Untagged work counts as practice, as it does everywhere else.

### 7. One next-lesson rule; the record and lesson reads

- The rule: the lesson queued after a record is `LessonOrder.next` stepping over Up next's "not a lesson" marks (`skipping:`, from the line's own ledger when Up next records, else the synced one), for the children who haven't had it and aren't already planned for it. That is the lesson the Given sheet's "Next:" line and Up next's strands name. `students-essentials` (read from its branch, not its worktree) adds `StudentUpNext`: a child's next lesson for the roster, the student page and `student_record`, which is Up next's pick for her, else her earliest plan. That answers a different question (what is she having next, not what comes after this lesson), and it reads the same `UpNextLoader`, so whichever branch merges second keeps both and they agree by construction; the loader's reads are where sharing pays (below).
- The reads (`Presentations/Index/SharedRecordReads.swift`): the whole-record index and the lesson catalog are read once per view context and kept until `ManagedObjectChangeFlag` says an input moved (an edit, a save on the coordinator including CloudKit imports, a reset). A context holding unsaved edits to what is read gets a fresh read and nothing is kept, so a write in progress (Claude's batch filing) sees its own rows. Up next's loader, the recorder's next-lesson queue and practice timing, Up next's check-first lines, the Checklist's Mark Presented and Claude's `record_presentation` read them. So Up next no longer re-reads every lesson and the whole record on every refresh, only after something changed.
- Not done: Up next's load still runs on the main thread. After a Given it has to rebuild once anyway, and moving the loader off the main thread changes `refresh` into an async call that every Today path and test depends on. `PresentationRecordIndex.readInBackground` is ready for it. Left for a later session.

### 8. Schema

Not started: `library-essentials` has no model version (its branch changes no `.xcdatamodel` against `today-one-list`), so the brief's rule is to stop before this step and report. The design stays as the brief gave it: an `outcome` on the per-child `LessonPresentation`, Up next marks as synced records, and then no more writing of the old practice states, group flags, automatic check-ins (Claude's calls still make them) and Keep Practicing spawns.

## Status

- [x] 1. One recorder, every path pointed at it, tests
- [x] 2. One Given sheet (small group and whole class), MCP outcome words
- [x] 3. Given on every unrecorded Today row; Look first buttons; 44 pt targets
- [x] 4. End-of-day sweep replaces "Given or not?"; the 3:45 chat can open it with `cosmicdaybook://sweep` (the chat's prompt lives outside this repo: add the link there)
- [x] 5. Today holds what's accepted; Next up panel; daily limit on Up next's adds
- [x] 6. Weekly look in the Up next week grid
- [ ] 7. One next-lesson rule and one shared cached record index: done. Up next's load off the main thread: not done (see Design › 7)
- [ ] 8. Schema: outcome on the per-child record; Up next marks as synced records. **Stopped:** `library-essentials` has no model version yet (see Design › 8)
- [x] Builds, full suites, pictures, summary (below)

## Summary (2026-12-04)

What changed, in plain words:

- **One way to say "given".** Today's Given, the sweep, a Ready row's one-click Presented, Siri, the command bar, the Checklist's Mark Presented and Claude all record a lesson the same way now. Each child is Had it, Practising, Not ready or Absent (Absent comes from attendance), and can also be marked Mastered. Practice is made only when you turn Practising on. The next lesson in the strand goes onto Next up with no date, for the children ready for it. Undo takes back everything one Given wrote.
- **One Given sheet.** Every child gets one row, and there is an Everyone row. Earlier practice can be answered right there. A Day chip covers lessons from another day. A big group shows one summary line and lists only the exceptions. Claude's `record_presentation` takes the same words (`had_it`, `practising`, `not_ready`, `absent`, `mastered`), and the old words still work.
- **Given on every Today row.** A lesson not yet given opens the Given sheet; a given one opens the presentation window as before. The "check first" lines under a child have Still going, Done and Mastered buttons, and the small buttons are bigger on iPhone and iPad.
- **Before you go.** A line at the top of Today's lessons, or the `cosmicdaybook://sweep` link, opens every lesson dated today or earlier that wasn't answered. "Given, all had it" records it on its own day, "Given…" opens the sheet set to that day, and "Back to Next up" only takes the date off. Nothing closes or deletes a plan by itself.
- **Next up** under Today's lessons: undated plans, longest wait first, with Add to Today.
- **Weekly look** in the Up next week grid: days since each child's last lesson per subject, practice older than three weeks, and "Mastered?" questions.
- **One next-lesson rule and shared reads.** The lesson queued after a record is the one Up next names. Up next no longer reads every lesson and the whole record again on every refresh.

Checked:

- Mac (Debug and Release) and iOS builds have no new warnings.
- The whole notebook suite passed on 2026-12-04: 5218 tests in 854 suites.
- The Daybook Assistant built and passed its whole suite on its iOS 26.5 iPhone SE: 663 tests in 93 suites.
- Pictures are in `docs/Pictures/Lessons essentials/`: the sweep line with Next up, and the weekly look. The Given sheet, the sweep sheet, the new row buttons and the grid's Days since switch were not seen on screen (forms draw blank in a test): try them on the Sample Class before merging ([Tide row](tide://box/Areas/App%20Development/Cosmic%20Daybook/To%20do.md?text=Before%20merging%20lessons-essentials%2C%20try%20it%20on%20the%20Sample%20Class%3A%20the%20Given%20sheet%20%28Had%20it%20%2F%20Not%20ready%20%2F%20Absent%2C%20Practising%2C%20Mastered%2C%20a%20big%20group%29%2C%20Given%20on%20Today%27s%20rows%2C%20Before%20you%20go%2C%20Next%20up%2C%20and%20Days%20since%20in%20the%20Up%20next%20week%20grid)).

Not done:

- Step 8 (schema) waits for `library-essentials`' model version.
- Up next still loads on the main thread (step 7 is partial there).
- Add to Today has no daily limit of its own; the limit lives in Up next's engine and the day check line, which still say when a day is over it.
- The 3:45 chat's prompt (outside this repo) needs the `cosmicdaybook://sweep` link added ([Tide row](tide://box/Areas/App%20Development/Cosmic%20Daybook/To%20do.md?text=Add%20the%20cosmicdaybook%3A%2F%2Fsweep%20link%20to%20the%203%3A45%20End%20of%20the%20school%20day%20chat%2C%20so%20it%20opens%20Before%20you%20go)).
- The 35 unrecorded plans were not touched.
