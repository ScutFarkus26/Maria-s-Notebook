# Merged classes add-on

> **Working on it.**
> In short: the upper elementary + adolescents setup moves behind one synced "Merged classes" add-on, and Up next plans the adolescents only inside the teacher's own times with them, starting with lessons already planned for them, in small groups of about 3.

Branch `merged-classes`, based on `up-next-layers` 3b32d8b70 (2026-12-14). Design: Danny's plan doc "Plan: two classrooms as an add-on" (claude.ai doc 5cHM8p1WomtkdBZacU8GUc) and his answers there; mockups in artifact 8abybLqESSsBVz6GtSg3NE.

## Why

Danny teaches two classes merged into one: upper elementary and adolescents. The adolescents have their own day with other teachers, which is not entered and doesn't need to be. The app needs only his time with them (now Tue + Thu 10:15–11:00). Before this change:

- The adolescents were "on the line" the whole of any day with a turn in the adolescent room, so a lesson could be planned for them at 8:45 (Tue Dec 15: "The Concept of a Multiple" for three adolescents and one upper child).
- Lessons for adolescents and upper children were grouped together whenever they were due for the same lesson.
- A lesson that didn't fit in his time "flowed on" to the start of the day.
- Lessons already planned for them outside the Math/Geometry library were only counted, never placed.
- A normal teacher with no adolescent room got every room treated as one (`ScheduleDayResolver.turnRoomIDs` fallback).

## Design

**Add-on.** "Merged classes" in Settings › Add-ons, synced through iCloud key-value like the Jewish school add-on (`MergedClassesAddOn.enabled`, `MergedClassesAddOn.settings` JSON). Unset = on when the notebook has children of the other class and an existing setup (saved adolescent Up next days, or a guide-taught block in the adolescent room); off otherwise, so new notebooks start off. Off hides; nothing is deleted. The card holds: the other class (a level, default Adolescent), the teacher's times with them (weekday, start, length), the subjects Up next plans for them (default Math, Geometry), the lesson group size (about 3), and upper children who join sometimes (by id, in the JSON; no schema change).

**Migration.** With the settings key unset, times come from the guide-taught weekly blocks in the adolescent room (what plans today), else from the saved Up next `adolescentDays/Start/Length`, else none. Subjects from `adolescentSubjects`. Saving the add-on also writes the old Up next keys, and every Up next save keeps them, so an older build on the iPad keeps his times. Remove after two builds. The standard `adolescentDays` is now empty.

**Planning.** Behind `UpNextInput.otherClass` (nil = add-on off; the parity golden never sets it):
- Off: the other class isn't loaded into Up next at all.
- On: the other class is planned only on days with one of his times, in the add-on's subjects, never grouped with an upper child unless that child is on the "joins sometimes" list. Lessons already planned for them that day, in any subject, go first and take room in the time; the rest is filled with their best next lessons, split into groups of about the group size.
- Timing: their lessons are timed only inside his times with them. One that doesn't fit waits for his next time; it never flows on to the rest of the day, and gap-filling never moves it. Upper lessons don't use his time with them.

**Today.** His time shows as one teal block, "With the adolescents 10:15–11:00", with the small-group lessons inside, on the Mac and the iPad mini.

**Leaks.** `turnRoomIDs` no longer falls back to every room. Claude's tool help says "the teacher", not names. The ready-check exemption for adolescent math becomes "a group of the other class in the add-on's subjects, while the add-on is on".

**Attendance is not touched** (Danny, 2026-12-13: "Attendance should stay the same for me and the assistants in the assistants app"). Nothing under `Attendance/`, ParentLocker, the front-desk email, Siri attendance or the Daybook Assistant's attendance reads the add-on. Whether attendance should follow the split is a Tide row for Wed Dec 16.

## Choices made (Danny was away; change any of them)

1. Capacity: a time with them holds one small group per 15 minutes (45 minutes = up to 3 groups). The groups split the time evenly (6 adolescents in 45 minutes = two groups of 3, 22 minutes each, rounded to 5).
2. Upper lessons never use leftover minutes of his time with them.
3. A "joins sometimes" child joins only when she is due for the same lesson; Up next doesn't pull her in to fill a group.
4. "Already planned for them" means lessons planned for that day, not Inbox lessons marked ready.
5. When the Schedules turns and the saved Up next days disagree, the migration takes the turns, since they are what plans today.
6. On a day with time with them, an adolescent with nothing planned stays quiet (not "first in line").
7. New notebooks keep the starter "Adolescent room" lane; nothing uses it unless the add-on is on.

## Progress

- [x] Package A: settings, switch, migration, windows
- [x] Package B: planner, loader, timing
- [x] Package C: leaks and words (resolver, MCP text); the ready check went with D
- [x] Package D: Settings card, Up next summary row, Today block, ready check
- [x] Bug hunt (fresh reviewer, 11 findings) and fixes
- [x] Rebased onto main 0b3094def (build 072)
- [x] Tests and builds (below)
- [x] Manual updated

## Results

Bug hunt findings, all fixed:
1. Tue/Thu days that older builds saved for every notebook had turned the add-on on. Those default days alone no longer count.
2. The Sample Class could turn it on for a teacher who never set it. It now follows My Class.
3. With every time removed, Up next fell back to the Schedules turns. Once the settings are saved, empty times plan nothing.
4. Timing pulled a later day's group into today's time. It now shares a time only among that day's lessons, and gives a child at most one lesson in each time.
5. A group could hold only joiners. The other class is now split first, and joiners are spread into its groups.
6. A cancelled turn on Schedules still planned the time. A time backed by a turn is skipped on a day the turn is cancelled.
7. A planned lesson with no name showed blank. It now reads "A lesson".
8. A plan on a day with no time with them was pulled into the next time. It is left on its own day.
9. Today could miss the block on first load. It now reads the switch first.
10. With the add-on off, a turn in the adolescent room counts as the guide away, not as free lesson time.
11. The Dec 15 test is stronger.

Tests (iOS simulator, 2026-12-14):
- Whole notebook suite: 5,666 tests in 921 suites. One failure: an old timing case gave one child four lessons in one time, which the new rule (one lesson a child per time) no longer allows. Its suite passes after the fix.
- Time-zone suites under `TEST_RUNNER_TZ=GMT-0800`: 22 tests pass.
- Daybook Assistant: builds, and its whole suite passes (623 tests in 92 suites, on the leased iPhone 17; the iOS 26.5 runtime for the SE is no longer installed).
- The Mac build succeeds.

Attendance: nothing under `Attendance/`, ParentLocker, Siri attendance or `Daybook Assistant/` changed or reads the add-on. The only Assistant-compiled file changed is `ScheduleDayResolver.swift`, and only for a notebook with no adolescent room.
