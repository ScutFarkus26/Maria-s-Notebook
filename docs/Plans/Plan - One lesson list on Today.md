# One lesson list on Today

> **Working on it.** (started 2026-12-02 on branch `today-one-list`)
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

## Status

- [ ] 1. Model lookup (`cardsByPlanID`, `card(for:)`, strand position) + tests
- [ ] 2. `LessonListRow` optional parts (chip, tags, strand position, child lines, open / compact) + picture tests
- [ ] 3. The agenda passes the pick; both lists still show
- [ ] 4. Given / Not ready / Not today on rows, sheets lifted to TodayView, ⌘↩, absent handling, non-rotation lessons, tests
- [ ] 5. Up next cards removed, non-Next rows compact
- [ ] 6. Inline Given / Not given, day check line with conflicts, tests (incl. `answerGiven`)
- [ ] 7. Docs, file headers, full test suites
