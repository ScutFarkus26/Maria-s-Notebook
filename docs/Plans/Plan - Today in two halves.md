# Today in two halves, with wrap-up

> **Done 2026-12-10** (f1ad132ab).
> In short: Today's lessons split into Morning and Afternoon under one "Needs you" card, the rest folds into three "Also today" lines, attendance becomes a toolbar button on iPad, and from 3 PM Today turns into a wrap-up page.

Status checklist at the bottom. This file is the handoff: a fresh session reads it and continues from the first unticked box.

Design (claude.ai, Danny's): plan https://claude.ai/artifact/PvxRc7MX21QbQ7We8jnjM3 (his answers inline at the bottom), mockups https://claude.ai/artifact/FHwKdTjCbVuxCgfp6mUoMw (boards TodayA and TodayC). Danny picked A + C on 2026-12-10 and said "Start now" at 7:59 PM ET.

Branch `today-two-halves`, from `origin/today-pages-panel` (780e959ea), which is main 856a5b2b2 plus the lesson pages panel and teaching view. Not merged to main, no TestFlight until Danny says.

## Danny's answers

1. The attendance band leaves Today on iPad and becomes a toolbar Attendance button ("16 of 18 here") that opens the same attendance view as a sheet. Nicole takes attendance on the Assistant. The Mac keeps its band (the plan's Mac step doesn't move it).
2. Wrap-up switches on by itself at 3 PM on a school day (`TodaySweepCount.endOfDayHour`), and can be switched back. The choice is remembered for that day, on that device only (local `UserDefaults` keyed by date, like the day-card dismissal). Nothing synced.
3. The pages panel branch is merged first (it is the base).
4. The Lessons library is not changed.

## Limits

Layout only: no schema change, no new synced data. Every write goes through a writer that already exists (`LessonRecorder.give` and its `Undo`, `LessonSweep.backToNextUp`, `DayPeriod.applied(to:)` for a half change, the agenda order rows). Verify with the Sample Class, simulators and tests only. A Debug build on the Mac opens the real notebook, and so does the macOS test host.

## Decisions made while building

- **A lesson's half** (`TodayDayHalves.half`): a set time decides it (before noon is Morning); else the half its calendar slot is in (`DayPeriod(scheduledFor:)`), which is where Up next writes its pick (`UpNextWriter` puts a pick in its half's slot); else, for a lesson already given (its date is cleared when given), Up next's pick half, else the half of the time it was given; else Morning. The brief said "Up next's half first", but reading the pick first would make a dragged lesson snap back, since a drag writes the slot. On every lesson Up next placed, the two agree.
- **Given lessons stay in place, greyed.** The agenda used to leave given lessons out (they showed only in Done so far). They now stay in their half at their saved place. Done so far is unchanged.
- **One list, two halves.** SwiftUI can't drag a row between two `ForEach`es, so both halves are one `ForEach` with a non-movable heading row for each half (`TodayDayHalves.rows`); a drop below the Afternoon heading moves the lesson to the afternoon slot (`DayPeriod.applied`). Given lessons and lessons with a set time can't be picked up.
- **Meetings have no time.** `MeetingScheduler` always books a meeting for the start of a day, so no booked meeting carries a time and none can sit in a half. Booked meetings go with "Due for a meeting" under Also today › Meetings and work (open question 1).
- **"Not given" in wrap-up** is the sweep's "Back to Next up": the plan stays, undated, waiting with its children. The old Up next "Not given" ledger mark has no writer any more, and no new storage is added.

## What it cuts (CLAUDE.md standing rule)

- The Up next strip as a section: its notices move into Needs you, its three buttons into the + menu.
- The Up next week preview row (the five little day tiles). The Week grid in the + menu shows the same week in full. Danny decides whether it should come back (open question 2).
- The "Before you go" sweep line above the lessons: it is a Needs you row now.
- The attendance band on iPad.
- Eleven section headers become three Also today lines.

## Steps

1. **Needs you card.** One section gathering what the Up next strip and the sweep line show: unanswered lessons, the day check's clash and over-limit lines, no-strand lines, picks not on the calendar, Up next's question flags (with their buttons), Not today (put back), "waiting on the Mac", and a failure message. One row each, a count and one button that opens the screen that fixes it. Hides when empty. Week grid, Plan a lesson and Mark ready move to the + menu.
2. **Morning and Afternoon.** The Lessons section splits by half (rule above). The Next card stays on the first lesson not given. Given lessons stay in place, greyed. Reorder within a half; dragging across moves the lesson to the other half.
3. **Meetings.** Booked meetings (no time, see above) and Due for a meeting go under Also today › Meetings and work.
4. **Also today.** Three lines that open in place: Who's next (Next up, Ready for a next lesson, Following presentations), Meetings and work (booked meetings, Due for a meeting, Gone quiet, Schedule), Todos and the rest (Todos, Restock, Watching, Recent observations, Calendar, Done so far). Each shows a count; an empty line hides.
5. **Attendance button (iPad).** The band leaves Today; a toolbar button with "16 of 18 here" opens the attendance view as a sheet.
6. **Wrap-up mode.** A Teaching / Wrap-up switch, automatic at 3 PM on a school day, remembered for the day if changed. Wrap-up shows: 1) answer what wasn't recorded, oldest first, on the page (Given / Not given, with undo); 2) today's lessons still open; 3) tomorrow's lessons with Print pages (`NextDayPages`); 4) jot an observation and todos due. The sweep sheet stays for its other entry points (the 3:45 chat link).
7. **Mac.** Left column: Needs you, Morning, Afternoon. Right column: Also today, open by default.
8. **iPhone.** The same order in one column.
9. **Tests, pictures, manual.** Update the section-order tests, add tests for the half split and the 3 PM switch, Sample Class pictures, the user manual.

## Open questions for Danny

1. Booked meetings have no time, so they can't sit in Morning or Afternoon. They're under Also today › Meetings and work. **Danny, 2026-12-10: meetings go in with the lessons, since they are what's next for him to do.** Three ways were mocked up; **he picked way 1, one running order** (2026-12-11). Built: a booked meeting is a row among the lessons (`TodayRunningOrder`), dragged like a lesson, and the Next row with Start (⌘↩) when it reaches the top. Its half is its place in the day's saved order (`CDTodayAgendaOrder`), which now carries a marker row for the Afternoon heading (`AgendaItemType.afternoonStart`, a fixed id); no schema change. A new meeting lands after the first lesson not yet given and is saved there at once, so it doesn't hop behind the next lesson when that one is given. Also today keeps only "Due for a meeting". A device still on an older build saves only the lessons' places, so until every device is updated a meeting may jump place or half after a drag there.
2. The Up next strip's five-day preview tiles moved to Also today › Who's next, as "Rest of the week". Keep them there, or leave them to the Week grid? **Danny, 2026-12-10: mock up both.** **He picked option 2** (2026-12-11): the tiles are gone; one line, "Rest of the week: 5 Fri · 1 Mon …", with a Week Grid button (`TodayRestOfWeekLine`).
3. "Not given" in Wrap-up puts the lesson back on Next up (the old "Not given" mark had no reader any more). Is that what you mean by Not given? **Danny, 2026-12-10: yes.**
4. On an 11-inch iPad held upright, the Attendance button has no room and folds into the ••• menu (with the class control and +). Sideways it shows "Attendance" beside the class control. Fine, or should it go somewhere else upright? **Danny, 2026-12-11: OK as it is.**

## Progress

- [x] Branch made from the pages panel branch; compile check
- [x] 1 Needs you card
- [x] 2 Morning and Afternoon
- [x] 3 Meetings under Also today
- [x] 4 Also today
- [x] 5 Attendance button (iPad)
- [x] 6 Wrap-up mode
- [x] 7 Mac columns
- [x] 8 iPhone order
- [x] 9 Tests, pictures, manual (pictures in `docs/Pictures/Today in two halves/`; the halves and the drag aren't pictured: the simulator's Sample Class has no lessons, since it copies My Class's library, which is empty on a new simulator)
- [x] Full test suite and both platform builds, once: 5,486 tests passed, 0 failed, on the iOS 27.2 simulator (2026-12-10); the Mac build compiles, its tests not run (they open the live notebook)
- [x] Follow-ups from Danny's answers (2026-12-11): meetings in the running order, Rest of the week as one line (iOS build compiles; 84 tests in the 8 Today and Up next suites pass; not seen on screen, since the simulator's Sample Class has no lessons)
