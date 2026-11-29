# Up next: an automatic lesson rotation (trial)

> **Status: building (started 2026-11-28).**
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
- **Strands, not album order.** Each child has a current strand (sequence) per subject; her next lesson is the next one in it she hasn't had. Danny picks her next strand by hand when she finishes one; the app never picks. Lessons that are teacher notes ("Initial Notes", "Practical Considerations...") are marked not-a-lesson and skipped.
- **Pick lessons, not children**: choose the day's lessons that cover the most children due in that subject, so groups hold.
- Groups up to 5; more ready -> split across days; per-lesson **Big group OK** (early Geography/Biology) -> everyone ready together. Danny's groups are social: keep a group together across a strand; only SUGGEST splits/regroupings/time changes as a line on the card, never regroup by itself.
- Lone child with others 1-2 school days behind on that lesson -> hold her, max 2 school days.
- Daily limit (setting, default 6), counting Danny's adolescent lessons that day; longest wait first; rest roll to tomorrow, first in line.
- Times: morning/afternoon half (DayHalfPlanner), avoiding co-teacher blocks (Schedules) and never one child twice in a half.
- **Targets**: a lesson with a target date ("aim for") goes first that day, counts toward the children's subject; the rest of the week re-plans around it. During the trial any future-dated planned presentation counts as a target, so dragging still works.
- Only TODAY's picks are written to the calendar, as ordinary planned presentations (`PresentationPlanner`), so the record, Assistant and 3:45 check keep working. The rest of the week is a computed preview, never stored.
- Missing child (absent, not ready, with a co-teacher): big share of the group (1 of 2, 2 of 3, 2 of 4) -> move the whole group a day; 1 of 4+ with others close behind -> give it without her, she joins the next group; move at most once, then it goes ahead; no group coming -> flag one-on-one.
- After a lesson (present-a-lesson sheet), per child: **Practice** / **Follow-up** (makes the work item) / **Nothing** / **Not ready**. The next lesson in the strand joins her line immediately (no practice gate); the practice shows as "check first" on that next lesson (reuse `WorkToShowFirst`).
- **Given** one tap on the card. **Not ready**: off this lesson, practice stays open, first in line for it tomorrow; twice on one lesson -> flag with choices (try again, re-present the last lesson, rest the subject a week). **Not today**: skip a child deep in work, not counted as not ready.
- Unrecorded plans from earlier days: ask "Given or not?" next morning. NEVER close, discard or auto-record a planned lesson (Danny, 2026-11-27).
- Year plan follows reality: when a lesson is given or a child marked not ready, that strand's later year-plan targets re-date themselves, only ever later. The picker ignores the year plan during the trial.
- Book reports and research stay in Work, not in the line.

## Views (see mockups)

1. Today › **Up next**: banners (unrecorded plans, subjects with no strand), morning/afternoon cards (subject chip, Target / Big group tags, children with "check first", suggestion lines, Given / Not ready / Not today), rest-of-week preview row with "first in line tomorrow".
2. **Week grid**: child x subject over the last 5 school days: given, today, preview day, not recorded, pick strand (tap to pick).
3. **Record sheet** additions: the four per-child choices and the "next in strand" line.
4. **Plan a lesson**: lesson, children, aim-for day, counts-as (Geography/Biology for History), preview of what moves.
5. Settings: limit per day, largest group, wait for group (2), postpones (1), not-ready flag (2), Big group OK per lesson.
6. MCP: `up_next` read (today + preview + grid) and set_target, so Claude's mornings use the same engine.

## Architecture (fill in from the code)

Pure, tested engine first (`Planning/Services/UpNext*`), reading `PresentationRecordIndex`, the sequence order (`BlockingAlgorithmEngine.buildNextLessonCache`, `LessonSequenceSettings`), attendance, Schedules and the school calendar; views stay thin. Data: prefer existing fields; Big group OK, current strand per child/subject, not-ready count and Not today may need storage. Any schema change follows CLAUDE.md's Core Data and CloudKit rules (optional/defaulted, backed up) and is named here before it is made.

## Status

- [ ] 1. Read the code; fill in Architecture; list any schema change and ask Danny before making it
- [ ] 2. Engine + tests (rotation, lessons-not-children, groups, hold, limit, targets, missing-child rules, last-5-school-days)
- [ ] 3. Up next on Today + morning write of today's picks
- [ ] 4. Record sheet choices, Given / Not ready / Not today
- [ ] 5. Week grid + strand picking
- [ ] 6. Plan a lesson (targets) + year plan re-dating
- [ ] 7. Settings + MCP tools
- [ ] 8. Full test run, branch pushed, Danny reviews; TestFlight only when Danny says
