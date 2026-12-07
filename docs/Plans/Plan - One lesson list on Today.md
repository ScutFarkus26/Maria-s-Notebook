# One lesson list on Today

> **Done 2026-12-04** (d6251e662). Reached main inside the library and lessons work; the questions below are still Danny's to answer.
> In short: Today draws each lesson once, in the Lessons list, with the useful parts of the Up next cards moved onto its rows; Up next shrinks to a strip of notices and buttons above the list.

Status checklist at the bottom. This file is the handoff: a fresh session reads it and continues from the first unticked box.

Design (claude.ai, Danny's): plan https://claude.ai/artifact/62yoRyA6wbiUpg11SyEMfD, mockup https://claude.ai/artifact/KZFLGzJrkrroixK3BWVvSR. Approved 2026-12-02 11:20 PM ET; built overnight without Danny.

## Why

Today drew each of the day's lessons twice: an Up next card (`Planning/UpNext/UpNextCardView.swift`, three buttons each) and again in the Lessons list (`Today/Views/Sections/TodayViewAgendaSection.swift`, `Today/Views/Rows/TodayLessonListRow.swift`). On Dec 2 the day held 12 lessons: 24 lesson blocks and 36 buttons, and the two lists recorded a lesson in different ways (the list kept absent children planned but made no practice; the Up next sheet made practice but ignored attendance).

## The cut

Mostly a cut on screen (CLAUDE.md: look for a cut with every feature):

- The Up next card list, its Morning and Afternoon headings and three buttons per card (`UpNextCardView`). A small "PM" tag on a row replaces the headings.
- The "Still practicing" line and the "Given — Quick Note" and Present buttons on rows that now have the Given sheet, which covers both.
- The "Were they given?" review sheet (`UpNextReviewSheet`), replaced by Given / Not given buttons in the strip.

## Design

- The **Lessons list** stays: it holds every lesson of the day, adolescent lessons and lessons Up next didn't pick included, and owns reordering and ⌘↩. Section order and `TodaySectionVisibility` are unchanged.
- **Rows join picks** by `UpNextPick.planID == CDLessonAssignment.id.uuidString` (`UpNextTodayModel.cardsByPlanID`, `card(for:)`).
- **The Next row** (first lesson not yet given) is drawn open: set time, subject chip, strand position ("Lines · 3 of 7", the lesson's place in `input.strandLessons[strand]`, so not-a-lesson entries are skipped), Target / Big group tags, lesson-plan button, one line per child ("check first", absent children struck through), Up next's suggestion lines, one prominent **Given** (⌘↩), and Move absent.
- **Other rows are compact**: time (or "AM"/"PM" from the pick's half when no time is set), chip, title, one line of names, "6 of 7 here", plan button, an orange dot when a child has practice to check, and a "…" menu.
- **The menu** on every row: Given…, Not ready… and Not today… (rows with an Up next pick: both are rotation marks), Bump, Move absent, Add note.
- **Given** opens the record sheet (`UpNextRecordSheet`: Practice / Follow-up / Nothing / Not ready per child, and a note) for every lesson, adolescent lessons included (Danny, 2026-12-02). `UpNextTodayModel.record` takes the planned lesson; children outside the line get no ledger marks and no `UpNextYearPlanFollow`. Absent children (`PresentationRecorder.absentStudentIDs`, as `TodayMarkPresented` does) are not recorded and not marked Not ready: they stay planned, shown in the sheet as "Absent, stays planned". Sets `LessonQuickNoteTarget.shared.lastGivenID`. The record and take-off sheets open from TodayView (`TodayView+Sheets.swift`), not from a list row.
- **The note** on the sheet is saved through `QuickNote.save` (tagged "to fill in"), so the 3:45 prompt finds it. Default taken, not yet confirmed by Danny: one switch, `UpNextRecording.notesAreQuickNotes`.
- **The strip**: summary, Week grid / Plan a lesson / Mark ready, banners, "Given or not?" items inline with Given / Not given (first 3, then "Show N more"; look-back window unchanged), the day check line, "N picks are not on the calendar yet", and the rest-of-week preview. Nothing is ever closed, discarded or recorded without a tap.
- **The day check** (Danny: "it should account for conflicts"): "12 lessons today, your limit is 6" when the day's lessons pass `dailyLimit`, and conflicts: a child in two lessons in the same half, or a lesson in a half she is with a co-teacher (from `AwayTimes`). Names the child and what clashes; moves nothing.

## Steps

Each step builds and passes its tests before the next.

## What was built

- **Rows**: `Today/Views/Rows/TodayLessonListRow.swift` (`LessonListRow` forms `.standard`, `.open`, `.compact`; `LessonRowUpNext`, `LessonRowAction`); the agenda (`TodayViewAgendaSection.swift`) draws the Next row open and the rest compact, and builds the … menu and the context menu from the same actions.
- **Check first**: `TodayViewModel+CheckFirst.swift` (was +StillPracticing) gives each lesson child → "Check first: … practice" (`WorkToShowFirst.checkFirstLine`), the same words Up next used.
- **Given**: `UpNextTodayModel.given(for:…)` and `record(_:_:…)` in `UpNextTodayModel+Actions.swift`; `UpNextRecordSheet` takes an `UpNextGiven`. The sheets open from `TodayView` (`TodayView+Sheets.swift`, `TodayView+QuickNote.swift`: `openGiven`, `openTakeOff`). `markLessonPresented` left the agenda; `LessonQuickNote.markGiven` and `TodayMarkPresented` are now used only by tests (a cut for later, Danny's call).
- **The strip**: `UpNextSectionView` (summary and buttons, notices, preview), `UpNextGivenOrNot` (inline "Given or not?"), `UpNextDayCheck` (pure lines plus `UpNextTodayModel.updateDayCheck`, called from `TodayViewModel.reload`; today's Schedules picture comes from the loader's `awayToday`), `unplacedLine`. `UpNextCardView.swift` became `UpNextStripParts.swift` (chip, tag, preview row); `UpNextReviewSheet` and the model's `Unrecorded` banner are gone.
- **Tests**: `UpNextTodayModelTests` (+Rows, +Given, +Strip with `answerGiven`), `UpNextDayCheckTests`, `TodayOneListPictureTests`, `LessonLoopScreenTests`.
- **Pictures** (sample names, drawn from the real views): `docs/Pictures/One lesson list/` (`one-list-rows-*`, `one-list-strip-*`, iPhone and Mac widths, light and dark); `docs/Pictures/Lesson loop/today-next-card-*` redrawn.
- **No schema change.** Nothing records, discards or moves a plan without a tap.

## Open questions for Danny

In Tide: [Answer the questions](tide://box/Areas/App%20Development/Cosmic%20Daybook/To%20do.md?text=Answer%20the%20five%20questions%20at%20the%20end%20of%20the%20One%20lesson%20list%20on%20Today%20plan%20%28note%20default%2C%20Sample%20Class%2C%20Not%20ready%20on%20every%20row%2C%20two%20leftovers%2C%20the%20day%20check%29).

1. The Given sheet's note is saved as a quick note tagged "to fill in" (the coordinator's default). Keep it, or save it as a group note? One switch: `UpNextRecording.notesAreQuickNotes`.
   **Settled** by Lessons essentials (2026-12-04): the one Given sheet saves its note as a quick note; the switch is gone.
2. Up next stays off in the Sample Class (its marks would land in the real notebook's app-wide ledger), so on the Sample Class the rows have no chips and there is no strip. Turn it on there with a separate ledger?
   **Danny, 2026-12-06: "why not... put it on".** Built in [Plan - Today follow-ups](<Plan - Today follow-ups.md>).
3. Not ready and Not today show only on rows Up next picked (they are rotation marks). Offer them on every row?
   **Danny, 2026-12-06: no** ("Why would I put them on other lessons?"). The Given sheet has Not ready per child, and Bump moves a lesson.
4. `TodayMarkPresented` and `LessonQuickNote.markGiven` are left for tests only: remove them?
   **Settled** by Lessons essentials: both removed.
5. The day check counts every lesson on Today's list (given ones too, adolescent lessons too) against the daily limit, and conflicts are a child in two lessons in the same half, or a lesson during a co-teacher's group or after she leaves early. Is that what "account for conflicts" meant?
   **Danny, 2026-12-06: yes.** Conflicts are for children who are not available; two lessons in the same half is a warning he can ignore. Unchanged.
6. Given in the strip's "Given or not?" records an earlier day's lesson for everyone on it in one tap, with no sheet and no undo (as the old review sheet did). Add a confirm step?
   **Settled** by Lessons essentials: "Given or not?" became the end-of-day sweep, whose Given leaves out children marked absent, opens the sheet when someone was, and has Undo.

Also decided 2026-12-06: the "N children need a lesson" card goes (Up next already puts the children waiting longest first). Built in [Plan - Today follow-ups](<Plan - Today follow-ups.md>).

## Not checked on screen

The running Today screen was not seen: simulator access wasn't granted overnight, so the checks are tests and `ImageRenderer` drawings of the rows and strip parts. In Tide: [try Today on a school day before merging](tide://box/Areas/App%20Development/Cosmic%20Daybook/To%20do.md?text=Before%20merging%20today-one-list%2C%20try%20Today%20on%20a%20school%20day%3A%20Given%20from%20a%20row%20and%20%E2%8C%98%E2%86%A9%2C%20the%20%E2%80%A6%20menu%2C%20Given%20or%20not%3F%20in%20the%20Up%20next%20strip%2C%20and%20the%20day%20check%20line). `unplacedLine` is tested only for the empty case.

## Status

- [x] 1. Model lookup (`cardsByPlanID`, `card(for:)`, strand position) + tests
- [x] 2. `LessonListRow` optional parts (chip, tags, strand position, child lines, open / compact) + picture tests
- [x] 3. The agenda passes the pick; both lists still show
- [x] 4. Given / Not ready / Not today on rows, sheets lifted to TodayView, ⌘↩, absent handling, non-rotation lessons, tests
- [x] 5. Up next cards removed, non-Next rows compact
- [x] 6. Inline Given / Not given, day check line with conflicts, tests (incl. `answerGiven`)
- [x] 7. Docs, file headers, full test suites (2026-12-03: Mac build clean; notebook 5,197 tests, Assistant 663 on the iPhone SE iOS 26.5, zone suites under GMT-0800 46, all pass)
