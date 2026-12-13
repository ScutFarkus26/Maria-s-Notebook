# Giving a lesson

> **Working on it.** Built on branch `giving-lesson-flow`; waiting for the shared merge and full test run.
> In short: one flow for giving a lesson everywhere it can be given (Today, Up next, the lesson page, the teaching view, wrap-up, the child's page): Start and Finish on every lesson, a ready check when you tap a lesson, one "How did it go?" sheet with Got it / Shaky, per-child work lines, Needed first, notes, Not ready reasons, someone joined and follow-up together, then "What comes next".

This file is the handoff: a fresh session reads it and continues from the first unticked box in Progress.

Danny said "ok lets build" on 2026-12-12, 9:35 PM ET. Mockups: https://claude.ai/artifact/FjnMPFSrEnMvMxY3KwTRZa, rows "New 1-6", "Yours 1-4" and "iPad mini M1-M6". Designed for the iPad mini first, the Mac second.

## Base and rules

- Branch `giving-lesson-flow` off main 14440f71e, in `.claude/worktrees/giving-lesson-flow`. No merge to main, no TestFlight, no Debug build on the real notebook (Sample Class and tests only).
- This thread does a quick compile check and targeted tests, then pushes. One shared pass later runs the full suite and both platform builds.
- No Core Data or CloudKit schema change (see Storage). If one turns out to be needed, it goes in its own last commit and stops for Danny.

## Storage (no schema change)

| What | Where | Why there |
|---|---|---|
| Took part / Not ready / Away | `LessonOutcome` as now (`hadIt`, `notReady`, `absent` raw values kept) | Words only change |
| Got it / Shaky | Up next's marks, records only: `UpNext.shaky.<child>` = `lessonID\|day` | Independent of Practising / Follow-up, which `stampOutcomes` writes on `outcome`; only Shaky is kept (Got it is the default for a child who took part) and a later Got it on the same lesson clears it. Records only, never iCloud key-value storage, so the recorder's Undo takes it back. |
| Why not ready | Up next's marks, records only: `UpNext.notReadyWhy.<child>` = `lessonID\|day\|practice\|support\|again` | Read by the ready check and meetings |
| Needed first | `WorkModel.scheduledReasonRaw = "neededFirst"` | An unused string on the work row: synced, backed up, undone with the row. `sourceContextType` is taken (She chose). |
| Due day | Not stored: the school day before her next planned lesson in the strand, or the same lesson planned again for her (`NeededFirstWatch.lessonDay`, `PracticeCheckInTiming.schoolDay(before:)`) | Worked out when What comes next, Getting ready, the quiet notes and meetings ask, so moving the lesson moves the due day. `dueAt` stays untouched. |
| Per-child note | `QuickNote.insert(students: [child])` | As the group note, one child |
| Follow-up together | One follow-up copy per ticked child, linked as one assignment (`WorkAssignmentService.link`), so each reads "with Toba, Shira" | The existing group-work shape |
| Someone joined | Added to the plan inside the recorder's undo, recorded Took part, her strand pick turned on | The enrollment guard applies |

## Phases

Each phase: the model and its tests first, then the iPad mini screen, then a commit.

1. **Words.** "Given" (the button) → "Finish"; the sheet title → "How did it go?"; Had it / Not ready / Absent → Took part / Not ready / Away. "Given" as a state (the green label, "Given today") stays. Files: `Presentations/Session/LessonRecorder.swift` (titles), `Planning/UpNext/GivenSheet*.swift`, `GivenAnswers.swift` (lines), `Today/Views/Rows/TodayLessonListRow.swift`, `Today/Pages/LessonTeachingView.swift`, `Planning/RunningList/UpNextLessonSheet.swift`, `Today/Sweep/*`, `UpNextTodayModel+Actions.swift` (lines), tests that pin the words.
2. **Start and Finish everywhere.** One shared flow (`Planning/LessonFlow/LessonFlowHost.swift`) that every surface uses: Start (one tap when nobody's away and no earlier practice is open; otherwise the slim Start sheet), "Give it now?" for a lesson planned on another day (moves it into today, starts it, asks Up next to refill that day), Finish. The Start sheet's away choices: move the whole group, give it without her and give it to her later today, or give it to her next school day. "Not today" goes. Files: `Planning/RunningList/UpNextStartSheet.swift`, `UpNextLessonSheet.swift`, `Today/Pages/LessonTeachingView.swift`, `Today/Views/Rows/TodayLessonListRow.swift` and Today's row builders, `Students/Detail/GiveLessonSheet.swift`, `Today/Support/TodayAbsentMover.swift` (later today).
3. **Ready check.** `Planning/LessonFlow/LessonReadyCheck.swift` (pure: each child's lesson before in the strand, Got it / Shaky / didn't have it, her open practice and follow-up on the strand, Needed first, Ready / Almost / Not yet; "2 of 4 ready"; 9 or more children fold the ready ones) and `LessonReadyCheckSection.swift` (the top of the lesson page, with Give it now, Give it without <child>, and Later: This afternoon / Tomorrow / In 2 days / Pick a day…). No warnings for fixed adolescent math groups or one-child catch-up lessons. Files: `UpNextLessonSheet.swift`, the lesson page on Today and the child's page.
4. **How did it go?** `GivenAnswers` grows: group note, Got it / Shaky, per-child Practice and Follow-up lines with Needed first each, She chose by default, per-child note, Why not? (More practice / More support / Present again), + Someone joined, Follow-up together, earlier practice answered at Start not asked again. `LessonRecorder.Choices` and `write()` write all of it; every path only gathers answers. Files: `Planning/UpNext/GivenAnswers.swift`, `GivenSheet.swift`, `GivenSheetRows.swift`, `Presentations/Session/LessonRecorder*.swift`, `Planning/LessonFlow/LessonFlowMarks.swift` (the ledger keys), `UpNextTodayModel+Actions.swift`, `Students/Detail/GiveLessonSheet.swift` (Record as given opens the sheet).
5. **What comes next.** After Done: each child's next lesson and when (Up next's plan), the work due before it with its due day, Not ready children with the step chosen. Looks good / Change a day…. A Needed first item not done by its due day makes Up next propose a later day for her next lesson (a quiet note, and on the ready check); not Needed first only warns. Files: `Planning/LessonFlow/WhatComesNext*.swift`, `Planning/RunningList/UpNextNotesView.swift` and its builder.
6. **Work page: Getting ready.** A "By next lesson" view grouping open work under the lesson it leads to, soonest first, with due day, On track / Behind, Done. Files: `Work/Page/ChildrenWorkView*.swift`, new `Work/Page/GettingReady*.swift`.
7. **Wrap-up.** One-tap Finish stays for lessons that need nothing; Math and Language lessons, or one with a Shaky or Not ready child, open the sheet. "Given today" rows with no work set get "Add work…". Files: `Today/Sweep/TodayWrapUpSections.swift`, `TodaySweepViews.swift`.
8. **Teaching view bar.** Started › Finish › Next lesson as steps, only the current one prominent. File: `Today/Pages/LessonTeachingView.swift`.
9. **Meetings.** "From her lessons since <last meeting>" at the top of the meeting context: Shaky and Not ready marks, notes about her and group notes, Needed first or late work. File: `Students/Meetings/Session/MeetingContextPane.swift` and its loader.
10. **Claude.** `record_presentation` (and the tools that share its schema) take understanding, per-child notes, a group note, needed first, joined children, a together follow-up and a not-ready reason. Files: `Services/MCPServer/MCPNotebookTools+Presentation*.swift`, `MCPToolRegistryTests`.

## What it cuts

- "Not today" on the Start sheet (Move to tomorrow does the same).
- The Given sheet's one shared "Follow-up work" section: each child's follow-up has its own line, and a shared piece is Follow-up together.

## Progress

- [x] 1. Words
- [x] 2. Start and Finish everywhere
- [x] 3. Ready check
- [x] 4. How did it go?
- [x] 5. What comes next
- [x] 6. Work: Getting ready
- [x] 7. Wrap-up
- [x] 8. Teaching view bar (built with step 2)
- [x] 9. Meetings
- [x] 10. Claude's tools
- [x] Targeted tests (105 in 14 suites pass), iOS compile check, Mac compile check; branch pushed
- [ ] Shared pass: merge, full suite, both platform builds (another thread)

## Simplified or skipped

- **Up next refilling the slot.** "Give it now?" moves a lesson into today; the slot it leaves is filled by Up next's own next refresh, not by a top-up call.
- **Due days are worked out, not stored.** A piece of work is due the school day before the child's next planned lesson in that strand (`PracticeCheckInTiming.schoolDay(before:)`), read when What comes next, Getting ready, the quiet notes and meetings ask. Work keeps no due date, as before, so moving a lesson moves the due day with it.
- **Needed first late: proposed, not moved.** Up next's quiet notes say the work isn't done and propose the school day after the lesson's day; the lesson isn't moved for him. Late work that isn't Needed first only shows as Almost on the ready check.
- **Wrap-up's "Not ready" trigger** reads Up next's earlier Not ready marks for the lesson. Shaky can't trigger it: Shaky is only known once the sheet is open.
- **Someone joined** adds any enrolled child to the plan; it doesn't pick her strand or check her place in it.
- **Change a day…** on What comes next moves the whole plan of her next lesson, so every child on that plan moves with her.
- **Claude's tools.** The group note, a note about one child, her own work line and someone who joined were already in `record_presentation` (`group_observation`, her observation, `follow_up_detail`, any child named who wasn't on the plan). New: `understanding`, `needed_first`, `not_ready_reason`, `follow_up_together`.
- **No schema change.** Shaky and Why not ready are records-only Up next marks (`UpNext.shaky.*`, `UpNext.notReadyWhy.*`); Needed first is `WorkModel.scheduledReasonRaw = "neededFirst"`; together uses `WorkModel.assignmentID`.
- **The ready check doesn't show Up next's proposed later day.** The proposal shows in Up next's quiet notes; the ready check shows the child as Not yet with "…is needed first".
- **The allowed exceptions** (adolescent math group, one-child catch-up) apply on the ready check only; late Needed-first work in the quiet notes is listed for every child.
- **More practice** files the practice on the lesson she wasn't ready for, Needed first; the ready check, Getting ready and the quiet notes read it as leading to that same lesson when it's planned for her again.
- **Not checked on a device.** Tests and compile checks only; nothing was opened on the iPad, iPhone or Mac.
