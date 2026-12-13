# Giving a lesson

> **Working on it.**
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
| Due day | `WorkModel.dueAt` = the school day before her next lesson in the strand (else three school days after, as `PracticeCheckInTiming`) | Screens that need it live (Getting ready, the ready check) work it out from the next plan's day; `dueAt` is the day set at Finish. |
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

- [ ] 1. Words
- [ ] 2. Start and Finish everywhere
- [ ] 3. Ready check
- [ ] 4. How did it go?
- [ ] 5. What comes next
- [ ] 6. Work: Getting ready
- [ ] 7. Wrap-up
- [ ] 8. Teaching view bar
- [ ] 9. Meetings
- [ ] 10. Claude's tools
- [ ] Targeted tests, iOS compile check, Mac compile check; branch pushed

## Simplified or skipped

(Filled in as the work goes.)
