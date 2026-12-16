# Polish words

> **Working on it.**
> In short: one word for giving lessons (Given), Up next for the undated plans that were the Inbox, To-do for Todo, Today's names that no longer echo Up next, Gone quiet out of Also today, clearer Settings names, and the half-day warning merged in; branch `polish-words`, not on main.

Danny's "do 2, 4, 5 and 6" from the polish list of 2026-12-15. Only what the screens say changed: code names, stored keys, UserDefaults keys, `TodayAlsoToday` raw values, `NavigationItem` raw values, MCP tool names, parameters and descriptions are as they were.

## What changed

### 1. Lessons are given (was Presented / Presentation / Present)

| Where | Old | New |
|---|---|---|
| Today › Done so far | Lessons Presented / No lessons presented yet | Lessons Given / No lessons given yet |
| Today lesson row (VoiceOver) | …, presented | …, given |
| File menu | New Presentation… | Give a Lesson… |
| Quick-capture button | Present | Lesson |
| Mac window placeholder | No presentation selected | No lesson selected |
| Onboarding | presentations, work items, and to-dos | lessons, work, and to-dos |
| Checklist cell menu | Mark Presented / Unmark Presented / Previously Presented | Mark Given / Unmark Given / Given Before |
| Checklist toolbar | Presented / Prev. Presented | Given / Given Before |
| Checklist selection bar | Present as a Group… / Presented / Previously Presented | Give as a Group… / Given / Given Before |
| Checklist cell card | Present… / Present with N others ready… / Presented <date>. | Give… / Give with N others ready… / Given <date>. |
| Checklist key-cap hint | P presented | P given |
| Checklist legend, status words | Presented; Not presented… | Given; Not given… |
| Checklist removal | Unmark Presented? | Unmark Given? |
| Readiness reason (Checklist, Today, Up next) | X not yet presented / X not presented | X not given yet / X not given |
| Class Grid key (VoiceOver) | Ready, Planned, Presented, … | Ready, Planned, Given, … |
| Curriculum cell sheet | Presentations; previously presented, date not recorded | Lessons Given; given before, date not recorded |
| Child's progress, sequence recap, lesson timeline, meetings tab | Presented, Presented on <date>, Not yet presented, No presentations yet | Given, Given on <date>, Not given yet, Not given yet |
| Ready to Present (Work page) | Ready to Present / Presented Today / Presented | Ready to Give / Given Today / Given |
| Following | Following Presentations / No Presentations to Follow / N school days since presentation | Following / No Lessons to Follow / N school days since it was given |
| Plan sheet | Plan Presentation; This will add the presentation to your inbox | Plan a Lesson; This adds the lesson to Up next, with no day yet |
| Lesson details sheet | Presentation Info / Presentation Notes / Needs Another Presentation | Lesson Details / Lesson Notes / Needs the Lesson Again |
| Lesson's own sheet | Delete Presentation… / Delete Presentation? / Remove from This Presentation / Record Presentation · N children / Presentation Not Recorded | Delete Plan… / Delete This Plan? / Remove from This Lesson / Record Lesson · N children / Lesson Not Recorded |
| Deleting a given lesson | Delete This Presentation? | Delete This Lesson Record? |
| Ready list deletes | Delete N Presentations… / Delete this presentation? | Delete N Lessons… / Delete this planned lesson? |
| Merge groups sheet | N presentations / Presentation removed / Remove from this presentation | N plans / Plan removed / Remove from this plan |
| Re-present (meetings, work, follow-ups, quick note) | Re-present / Re-present This Lesson / Present again / Needs Re-presentation | Give again / Give This Lesson Again / Give again / Needs the Lesson Again |
| Work detail | Next Presentation / From Presentation / Ready to present / Also presented to: | Next Lesson / From the Lesson / Ready to give / Also given to: |
| Messages and toasts | "Couldn't record the presentation…", "This presentation…", "Presentations merged", "Presentation recording undone" | the same with "lesson" |
| Siri | Mark Lesson Presented / Mark Presented | Mark Lesson Given / Mark Given; the old "presented" phrases still work beside new "given" ones |

### 2. Up next (was Inbox) and To-do (was Todo)

| Where | Old | New |
|---|---|---|
| Checklist | Add to Inbox / Remove from Inbox / I Inbox / In the Inbox under Brewing / In the Inbox, under Ready. | Add to Up next / Remove from Up next / I Up next / In Up next under Brewing / In Up next, under Ready. |
| Week calendar | Clear All to Inbox / Clear … to the Inbox? / Cleared to the Inbox | Clear All to Up next / Clear … to Up next? / Cleared to Up next |
| Given sheet's next lesson | Inbox chip; goes in the Inbox; Waits in the Inbox until you give it a day | Up next chip; goes in Up next; Waits in Up next until you give it a day |
| Meetings | Add Lesson to Inbox / Add to Inbox; Matched lessons go to the inbox; In the Inbox now | Add Lesson to Up next / Add to Up next; … go to Up next; In Up next now |
| Lesson sheet | Inbox Status; In the Inbox, not yet scheduled | Up Next Status; In Up next, no day yet |
| Elsewhere | In the inbox; in the inbox (suggestions); is in the Inbox; Mark ready sheet | In Up next |
| File menu, quick capture, sheets | New Todo… / Todo / New Todo / Edit Todo | New To-do… / To-do / New To-do / Edit To-do |
| Today, search, calendar, backups | Todos; No todos for today; 3 todos · Sep 18; Todo Deadlines; +N todos; Watch todo; snapshots & todos | To-dos; No to-dos for today; 3 to-dos · Sep 18; To-do Deadlines; +N to-dos; Watch to-do; snapshots & to-dos |

Settings search keeps both spellings ("To-dos", "Todos") and both Siri words ("Mark given", "Mark presented").

### 3. Today's names

| Old | New |
|---|---|
| Also today › Who's next (Next up, ready for a next lesson, following) | Lessons waiting (Waiting for a day, needs a next lesson, following) |
| Also today › Work and schedule (Work gone quiet, schedule) | Schedule (Rooms, turns and people today) |
| Also today › Todos and the rest | To-dos and more |
| Next up (the undated plans list) | Waiting for a day |
| Ready for a next lesson | Needs a next lesson |
| Wrap-up sheet: Back to Next up | Not given (as the Ready for tomorrow card already said); it goes back to Up next with no day |

**Cut from Also today:** Gone quiet (open work untouched 10+ days). The Work page's Needs checking list already holds every piece of it, with check-ins. Its rows stay in code because the agenda's row switch still reaches them.

**Looks like a duplicate too, not cut:** Following on Today repeats Following on the Work page (Today's "View all" opens it there). Today still loads the quiet work it no longer shows (`TodayScheduleBuilder`'s stale pass and `goneQuietItems`); taking that load out is a small follow-up that changes Today's tests.

### 4. Settings

| Old | New |
|---|---|
| Classroom — Sharing with your assistant | Classroom sharing — Share the classroom with your assistant (and every "Settings › Classroom" message now says "Settings › Classroom sharing") |
| Up next — Notes for Claude, subjects, the rules | Up next — Subjects, rules, special cases |
| School year — Days off, year start, rollover | School year — When the year starts, days off, a new year |
| School calendar — The year at a glance, events, notes | School calendar — Each day's notes, holidays and events |

The Up next page itself already puts the parts without Claude first (The basics, More rules, Special cases), shows its AI assistant part only while one is connected, and keeps Notes for Claude last, so it is unchanged.

### 5. Half-day warning

Branch `half-day-lesson-warning` (f0d10c389) merged in with no conflicts: Schedules and Claude's schedule replies warn when a child has two lessons in one half of the day.

## Skipped

- MCP tool titles and descriptions ("List Todos", "record_presentation" and the rest), save-log labels, code comments and the sample class's made-up notes.
- Attendance's "Present" (it means here) and the report stage "Presented" a child reaches when she presents her report to the class.
- The quick-capture typed prefix "Todo:" in the manual, which is what the parser reads.
- The manual's PDF (`Documentation/Generated/`) isn't regenerated here; the Markdown is updated.

## Progress

- [x] Words (Given, Up next, To-do) — commit "One word for giving lessons"
- [x] Today names, Gone quiet out of Also today
- [x] Settings names
- [x] Half-day warning merged
- [x] User manual
- [ ] iOS and Mac compile checks, the changed suites
