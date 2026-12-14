# Meetings at times

> **Working on it.**
> In short: a meeting is 10 minutes, may hold a set time, and appears among Today's lessons at its time; Up next books children who are due into free gaps and plans lessons around overdue ones; the class meeting rhythm is a setting with a per-child override.

This file is the handoff for the shared pass. Built on branch `meetings-at-times` off main 19647082b (build 071's base), 2026-12-13/14. Not merged; no schema change, no backup-format change, no TestFlight.

Mockups: https://claude.ai/artifact/QeRUGJ7cKiqwZss3guk9No.

## Danny's decisions

1. Every meeting is 10 minutes (`MeetingSettings.lengthMinutes`, one constant, no field).
2. A meeting's time is set when booking (optional), by dragging it in Today's list, or by Change time…. With no set time Today places it in a free gap.
3. A meeting with no set time only fills gaps and never pushes a lesson. One with a set time is pinned: Up next's timing plans lessons around it.
4. A quick Done with no notes is fine.
5. (2026-12-14) "Book due, overdue holds time": Up next books children due for a meeting into free gaps; once a child is overdue, her meeting holds 10 minutes and lessons fit around it. No double-booking; rhythm Off is respected.
6. (2026-12-14) "An overdue child should be scheduled the next available time": an overdue child's meeting goes to the next free 10 minutes from now (today) or the day's start (later days), ahead of the other unset meetings, most overdue first. It still holds its time (lessons plan around it). If that time passes unmet it moves to the next free time by itself, with no amber band (the band is only for times Danny pinned). No free time left today: she is the first meeting tomorrow.
7. (2026-12-14) Class default rhythm in Settings (every day, every week, 2, 3 or 4 weeks; standard 2 weeks), each child can override, including Every day.
8. (2026-12-14) Cuts: keep Done so far's "Completed Meetings" list; Skip This Time and Remove Meeting become one **Not Today** (menu, context menu, swipe Done / Later / Not Today): today's booking goes and she stays due, so Up next books her again the next school day (stopping her meetings is rhythm Off on her page); drop Today's "Due for a meeting" list (`TodayMeetingsDue`, `TodayMeetingsDueLine`, `meetingsDue`, `MeetingRhythm.mostOverdue`), so the Also today line is "Work and schedule"; drop the old saved-place meeting helper (`TodayRunningOrder.place` / `hasUnsaved`).

## How the time is stored

No new field. `CDScheduledMeeting.date` keeps the time of day; exactly the start of the day means "no set time" (`ScheduledMeeting+Time.swift`, `MeetingTime`).

Date audit (every reader and writer of `CDScheduledMeeting.date`): readers all compare by day range, `startOfDay` or `isSameDay` (Today's fetch, sidebar Coming up, roster booked days, the Meetings queue, MCP reads, the child's meeting button and week picker, `completeBooking`, work deletion by work id). Writers: `bookMeeting` and Today's sheets go through `MeetingTime.date`; `scheduleGroupMeeting` still normalizes to the start of the day. The Daybook Assistant doesn't read meetings. Existing rows are all start-of-day, so they read as "no set time".

## What was built

- `Students/Meetings/Rhythm/MeetingSettings.swift`: length, the class default (`UpNext.meetingRhythmDays`, synced key-value storage, standard 10 school days).
- `MeetingRhythm`: `.everyDay` (stored 1); class default read everywhere the old 10-day constant was; "every week while new" only when the class default is longer than a week; `isOverdue`.
- `Planning/RunningList/MeetingPlacement.swift` (pure): pinned, held and gap placement, free-start chips, `MeetingDueBooking` (who to book, who holds time).
- `MeetingRequests.swift`: reads a range's bookings into requests; `UpNextTimingDays.days` adds pinned and held meetings as guide-busy time so Up next plans around them.
- `UpNextMeetingBooking.swift`: in the Mac's morning write, books every enrolled child who is due, present and has no booking ahead (rhythm Off skipped).
- Today: `TodayMeetingTimes` places meetings by time in the Morning/Afternoon lists (`TodayRunningOrder.placeByTime`), met meetings stay dimmed in place ("✓ Met with X"), counts in the headings. New `TodayMeetingRow` (time column, Meet now / Done / Her page, ••• menu: Change time…, Let Today place it, Move to another day…, Not Today, Open her page; amber "Time passed · next free time is H:MM" with Move to / Meet now / Tomorrow; iPhone swipes Done / Later / Not Today and a context menu). Dragging a meeting pins it. The Next card skips unplaced or passed meetings.
- Quick Done (`MeetingQuickDone.swift`): a completed meeting with no notes, and the booking closes.
- Booking sheets (Today's Add Meeting / Change time, the child's meeting button) gain an optional time row with free-time chips (`MeetingTimeChips`).
- Settings › Up next › Meetings: the class rhythm, the length (read only) and a line on how Up next books.
- MCP: `schedule_meeting` takes `time` ("9:40", or "none" to clear); readouts say "at 9:40, pinned"; rhythm accepts `every_day`.
- Tests: `Cosmic Daybook Tests/Planning/MeetingPlacementTests.swift`.

## What the shared pass must test

- Full suite, especially `MeetingRhythmTests`, the meeting scheduler and MCP meeting tests, `TodayRunningOrderTests`, `UpNextParityTests` (with no meetings booked the planner must be unchanged), and the new `MeetingPlacementTests`.
- iOS and Mac builds.
- On a device: book a meeting with and without a time; drag one in Today; let a time pass and use the amber band; quick Done; swipe actions on iPhone; VoiceOver on the meeting row; the Settings choice syncing to the iPhone; the Mac's morning write booking due children.

## Caveats

- Overdue held meetings follow the clock (decision 6 above, replacing "from the start of the day"): Up next holds the next free stretch from its last refresh; Today re-places one whose time passed unmet at the next free stretch around the list's lessons, which only move at Up next's next refresh. A held meeting with no free time left shows "No free time left · she'll be met first thing next school day"; the next day's timing holds its first stretch (`MeetingRequests.holding(carried:)`), and the next morning's write books her again for that day.
- Auto-booking runs only in the Mac's morning write, once a day.
- Lessons not in the running list count for placement only when they have a set time.
- Held meetings are added before Up next's "unavailable" exceptions are applied; untested together.
- Not Today deletes today's booking (its message says Up next books her again next school day).
- An overdue child's held meeting waits for a lesson under way (`UpNextRunningListBuilder.underWayEnd`): started and not yet given, its length or until now.
- Not done: the Meetings queue's date sheet (`MeetingDatePickerSheet`) still books a day only; `student_record` shows no time.
- Unchecked: whether History shows a quick Done as a blank row.

## Cuts (Danny decided 2026-12-14)

See decision 8: the Completed Meetings list stays; the due list and the saved-place helper are gone; Skip and Remove are one Not Today.
