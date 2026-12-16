# Two lessons in one half of the day

> **Working on it.**
> In short: Schedules and Claude's schedule tools warn when one child has two or more of Danny's planned lessons in the same half of a school day (morning or afternoon), naming the child, the lessons and their times; it never refuses, and an Up next exception that lets a child have two that half quiets it.

Danny's rule (2026-12-13, Remote Control from the Lesson Planning project): a child can't have two lessons in the same half of the day unless he asks for it. On Monday 2026-12-14 Simma Zweig had The Concept of a Multiple at 9:45 and Subtraction at 10:45, and nothing flagged it: the only lesson warning on Schedules was two lessons less than 30 minutes apart, and `schedule_presentation` / `reschedule_presentation` said nothing.

## What it does

- **The rule** (`Schedules/Services/ScheduleDayResolver+TwoInHalf.swift`, `ScheduleDayResolver.twoInHalfWarnings`): plain values in, warnings out. The day's halves are the app's own (`ScheduleDayHalf`: before noon is the morning; an untimed lesson keeps the half it was planned in). One warning per child per half, listing every lesson she has then, in the half's order. A child named twice in one lesson, or a lesson listed twice, counts once. The Daybook Assistant compiles it with the resolver (added to its target in `project.pbxproj`), but the Assistant shows no warnings.
- **The warning** (`ScheduleDay.Warning.childTwoInHalf`): "Simma Z has two lessons this morning: The Concept of a Multiple at 9:45 and Subtraction at 10:45." An untimed lesson reads by its name alone; an untitled one reads "a lesson". A tap on it on the Schedules page scrolls to the first lesson.
- **Danny's yes** (`Schedules/Services/ScheduleDoubleUps.swift`): the Up next exceptions that let a child have two in a half (Settings › Up next › Exceptions, "may have 2 in a half day") are read for the day, and those children aren't warned about that half. Nothing new to set.
- **Where it shows:**
  - the Schedules page's warnings (`SchedulesPageModel`), through the resolver;
  - `weekly_schedules` with a `date`, in its Warnings list;
  - the replies of `schedule_presentation` and `reschedule_presentation` (`MCPNotebookTools.twoInHalfSuffix`, after the away sentences; not after `unschedule`). The plan is still made or moved.
- **Already in the app before this:** the week planner's cards mark a child booked twice in one half, and Up next's day check on Today and Ready for tomorrow names a child in two lessons in one half; Up next's own planning asks before it gives a child two (`UpNextHalfDayCheck`). This change does not touch them.
- **Kept apart from the overlap warning:** two lessons less than 30 minutes apart still warn as before ("…overlap."); that one is about Danny giving two at once, this one about the child.

## Decisions

1. A warning, not a refusal (Danny may want two on purpose).
2. The Up next exceptions are how Danny says yes; the "Warn me and ask when I put two in one half day myself" switch in Settings › Up next is about Up next's own asking, so it doesn't turn these warnings off. Open for Danny: should it?
3. On a day the guide is out, his set-aside lessons don't count (one "You're out" warning stands for them).
4. Not built here: the project's other scheduling rule (no upper elementary lessons Monday and Wednesday 10:15–10:45).

## Cut

Nothing obvious to take out: this reuses the resolver's warning list and the existing exceptions, and adds no screen or setting.

## Progress

- [x] Rule, warning case and exception reader
- [x] Schedules page and `weekly_schedules`
- [x] `schedule_presentation` and `reschedule_presentation` replies
- [x] Tests: `ScheduleTwoInHalfTests`, `MCPScheduleToolsTests` (two in one half), `ScheduleBusyDayTests`, `ScheduleDayResolverTests` (two) and its timed-warnings test updated where their fixtures gave a child two lessons in a half
- [x] Build (app, test bundle, Daybook Assistant) and focused suites; whole suite 5,531 tests passed 2026-12-14
- [ ] Pull request (not merged)

Not checked on a device yet: [check the warning once it's in a build](tide://box/Areas/App%20Development/Cosmic%20Daybook/To%20do.md?text=Once%20the%20two-lessons-in-one-half%20warning%20is%20in%20a%20build%2C%20check%20it%20on%20the%20Schedules%20page%20and%20in%20Claude%27s%20replies).
