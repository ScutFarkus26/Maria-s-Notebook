# Meeting rhythm and work chart

> **Done 2026-12-07** (42115d6e4).
> In short: each child gets a meeting rhythm on her own record (schema 28), shown on the roster, Today and to Claude, and the Given sheet gets Practice and Follow-up back, with a work chart in Children Working that shows every child's open practice and follow-ups.

This file is the handoff: a fresh session reads it and continues from the first unticked box in Status.

Danny approved both parts on 2026-12-06 (no school Mon Dec 7). Background: the Pottish-Lewis report (https://claude.ai/artifact/L4Zeq5yyFu7jbd6PrQ9jVk, "Meetings still have no rhythm" and "What stays and grows") and the work-chart mockup, board 4 "WorkChart" of https://claude.ai/artifact/SEDjgYba9YcrFkdThGaVp8.

## Base and rules

- Branch `meetings-and-work-chart` off main 251b3fb1c. No merge to main, no TestFlight.
- No writes to the live notebook: Debug builds open the real notebook, so the Mac app is never run, and the macOS test destination is never used (its test host opens the live store). Checks are iOS-simulator tests, the Sample Class and pictures drawn with ImageRenderer.
- No `-InitializeCloudKitSchema` run. The Development setup and the Production deploy of schema 28 are Danny's, together with the pending 26 and 27.

## The cuts (CLAUDE.md: look for a cut with every feature)

1. **The Meetings tab's hand-set "next meeting" date** (`StudentMeetingsTab`, "Schedule Next Meeting", saved to defaults). The rhythm says when she is due. The tab stops showing it and stops booking from it on Save to History. The stored draft value is kept (the Meetings workflow's own "Next meeting" chips still write it and still book from it on Complete: a booking is a real appointment, which the rhythm is not).
2. **The Meetings queue's one cadence for everyone** ("Every N school days" in the Meetings filter menu, `meetingsWorkflowDaysSinceThreshold`, default 7). The queue now asks each child's rhythm whether she has met recently enough, so the roster, Today, Claude and the queue agree. The setting's key is kept, unread. Danny can ask for it back.
3. **Given sheet**: the separate Practising chip becomes the Practice choice; nothing else goes.

## Part 1: Meeting rhythm

Decisions:

- **Unit: school days**, the same clock the Meetings queue already uses (`SchoolCalendarService.schoolDaysSinceCreation`, with the school-year reset: a meeting held before this year's first day doesn't count). Every week = 5 school days, every 2 weeks = 10, 3 weeks = 15, 4 weeks = 20.
- **Stored on the child's record**: `Student.meetingRhythmDays`, optional Integer 16 (schema 28, shared store, since Student is in the classroom share; additive). Nil = the default, 0 = Off, else school days.
- **Default**: every 2 weeks (10 school days) for every level, Upper Elementary and Adolescent alike (nothing in the code says otherwise). **A new child** meets every week (5 school days): new means within 6 weeks (42 calendar days) of the later of her start date (`dateStarted`) and her last level change (`dateLastPromoted`). A child with neither date is not new.
- **Last held meeting** = her newest finished meeting (`StudentMeeting.completed`), as the queue reads it. No stored due date.
- **Due** when Off is not chosen and she has never met this school year, or the school days since her last meeting are at least her rhythm. "Most overdue" = never met first, then the most school days past her rhythm.
- One pure rule, `MeetingRhythm` (Students/Meetings/Rhythm/), used by the roster, Today, the queue and `student_record`.

Where it shows:

- **Roster**: a "Met" column on the Mac table beside Observed, and a "Met 8 school days ago" line on the iPhone and iPad rows; overdue reads with the warning symbol and darker orange text, never color alone. "Never met" when there is none this year; Off shows "Meetings off".
- **Rhythm picker** (Default / Every week / Every 2 weeks / Every 3 weeks / Every 4 weeks / Off), on the child's Edit form and on her Meetings page (Notes › Meetings). The Default label says what the default is for her ("Default (every 2 weeks)").
- **Today**: in the Meetings section, a "Due for a meeting" line with the three most overdue children who are not absent today, each with Start meeting (opens the meeting with no booking).
- **Claude**: `student_record` reports `meetings.last_held`, `meetings.rhythm` (words), `meetings.rhythm_school_days`, `meetings.school_days_since` and `meetings.due`. `update_student` takes `meeting_rhythm` (default / 1 / 2 / 3 / 4 weeks / off).
- **Backup**: format 50 carries `meetingRhythmDays` on Student; an older backup leaves the record's own.

## Part 2: Given sheet choices and the work chart

Decisions:

- **Given sheet**: each child picks Had it (the default) / Not ready / Absent, and then, when she had it, one of **Practice** or **Follow-up** (or neither), plus Mastered. An Everyone row sets the outcome, Practice or Follow-up for all who are here. A "What to do (optional)" line shows when anyone has Follow-up. A quick note as now. (The mockup's layout: three outcome choices on one line, the add-ons on the next, which fits an iPhone row.)
- **Practice** makes one practice item ("Practice: <lesson>"); **Follow-up** makes one follow-up item titled from the What to do line (else "Follow-up: <lesson>"). Neither gets a due date, steps or a check-in.
- **Stored outcome**: `LessonPresentation.outcome` is a string, so `followUp` needs no model change. Follow-up holds the ladder's floor the way Practising does.
- **Claude**: `record_presentation` gains `follow_up` children and an optional `follow_up_text`.
- **Work chart** in Lessons & Work › Children Working: one row per enrolled child (test students hidden as the roster hides them), columns Math & Geometry, Language, Cultural, Other, her open practice and follow-up items (told apart by a symbol and the word, not color alone; report work and a group's shared rows left out), and the age of her oldest open item. Filter All / Upper / Adolescent. Tap an item: Still going / Done / Mastered (`LessonRecorder.settle`). Print / Share as a page (`PDFPrinting`).

## Status

- [x] 1. Plan written and committed
- [x] 2. Schema 28 + backup format 50, with migration and backup tests
- [x] 3. The rhythm rule, the queue reads it, and the cut in the Meetings filter menu
- [x] 4. Rhythm picker on the Edit form and the Meetings page; the tab's next-meeting date cut
- [x] 5. Roster "Met" column and row line
- [x] 6. Today's "Due for a meeting" line
- [x] 7. `student_record` and `update_student`
- [x] 8. Given sheet: Practice / Follow-up / What to do, recorder and `record_presentation`
- [x] 9. Work chart in Lessons & Work › Work (Chart, beside Open and History), with print and share
- [x] 10. Whole notebook suite and Assistant suite, iOS + Mac builds with no warnings
- [x] 11. Pictures (light and dark) in docs/Pictures, user manual, docs, push, report

## Not checked on screen

(Filled in at the end.)
