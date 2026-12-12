# Up next: children first

> **Working on it.** (started 2026-12-11 on branch `no-rotation-wait`)
> In short: Up next serves the child who has waited longest, makes even groups, keeps one lesson per child per half day, and drops the five-day wait in a strand.

Asked for by Danny on 2026-12-11 (over Remote Control, through the project's coordinator). Built on branch `no-rotation-wait`, stacked on `adolescents-up-next`. No schema change.

## What changed and why

- **No five-day wait.** Danny: no rule should make a child wait five days for the next lesson in a strand. The rotation window (`windowDays`) is gone; `UpNextLoader` still reads the last five school days for the week grid (`UpNextPlanner.gridDays`).
- **One lesson per child per half day.** Automatically at most one in the morning and one in the afternoon. A second lesson comes only after every child due has a first (`planDay` runs a second `pickRound`), goes last on the list (`UpNextPick.isSecond`), and must be a different subject. `UpNextTiming.placeOpen` defers a second morning lesson past noon and skips a second afternoon one (`.twiceInHalf`) to the next day.
- **He asks for it: he's asked first.** Pinning (running list), Plan a Lesson, and Claude's `arrange_up_next` pins and `set_target` (a `confirm` flag) all ask when the lesson would give a child two in one half (`UpNextHalfDayCheck`).
- **Children-first order** (`UpNextPlanner+ChildFirst.swift`): plans and targets first; then the child longest without any lesson leads; her strand that has waited longest (within 3 days counts as equal); classmates ready for the same lesson join. Ties go to the first lesson for someone, a strand a week untouched, a group of 3–4 (then 2 or 5), the longer wait, and momentum.
- **Holds for a group.** A child who would be alone, with a classmate 1–2 lessons behind, waits up to `waitForGroupDays` (2) school days on that strand while she has another strand's lesson. A strand a week untouched goes ahead anyway. A hold also holds in the second round.
- **Even groups.** Six or more split evenly (`evenGroups`), largest group setting still applies.
- **Absences.** When half or more of a group is out, the lesson waits up to `postpones` (now 2) school days. A child out tomorrow doesn't join a group lesson today.
- **Prerequisites** hold a lesson back until they're had.
- **Coverage.** A "No time today for X and Y; they go first tomorrow" line when time runs out (`UpNextTodayModel.missingOutLine`).

Ruled out on 2026-12-11 (Danny): Math and Geometry forced into the morning.

## Settings caveat

`postpones` syncs through iCloud keys; a stored value of 1 from before overrides the new default of 2. Settings › Up next › Wait for absent children shows and changes it.

## Next (pass 2, a fresh branch)

Not ready makes the group wait (more than two days, the rest go ahead) with a "Check she's ready" notice; practice before the next lesson; Present again / Struggling flags; keep together / keep apart; Biology, Geography and History as ordinary rotation subjects (History its own subject); the Groups cut.
