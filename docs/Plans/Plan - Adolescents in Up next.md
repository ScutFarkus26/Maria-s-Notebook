# Adolescents in Up next

> **Working on it.** (started 2026-12-11 on branch `adolescents-up-next`, stacked on `strand-album-order`)
> In short: the six adolescents join Up next for Math and Geometry, on strands like everyone else, with their lessons going first into Danny's adolescent time (Tuesday and Thursday 10:15–11:00 by default) and flowing like any other lesson when they don't fit.

## What Danny asked (2026-12-11)

- "I want to add my adolescents onto strands and have them in the mix during their scheduled times. For math, im going to have two groups of adolescents. They should be in the rotation, automatically fitting into the time I have scheduled for them."
- "groups can change. When I say groups I mean that Sarah Z Sarah M and Tiffy will have their math lessons together and the other three will be together, possibly with upper elementary students"
- "Math and Geometry for now. Scheduling will be flexible like all the others, but the default time should be 10:15-11 Tuesdays and Thursdays"

## Decisions

1. **Who:** every enrolled child at the adolescent level is on the line, listed after the upper elementary children. Up next plans them in Math and Geometry only; their other three subjects show as not planned on the week grid.
2. **When:** an adolescent is picked only on a day with Danny's turn in the adolescent room (a Schedules block in that room that he teaches). No turn, no adolescent lessons that day. So with the default turn each adolescent gets about two lessons a week. They alternate: the subject an adolescent had last isn't offered while the other has a lesson for her, so Tuesday's Math means Thursday's Geometry. (This was the five-day window's doing until that window was taken out on 2026-12-11; now it's its own rule, `UpNextPlanner.isCovered`.)
3. **The default time** is one Schedules block, "Adolescent math & geometry", Tuesday and Thursday 10:15–11:00 in the adolescent room, taught by Danny, naming the adolescents. Nothing adds it by itself: Settings › Schedules offers it on a tap (as it offers lunch, recess and quiet time), and only while no such turn exists, so two devices can't make two. Danny edits or moves it on the Schedules page like any block.
4. **Groups:** lessons, not children, are picked, as for everyone: whoever is on the same next lesson is one group, up to the largest group size. Sarah Z, Sarah M and Tiffy go together while their strands keep them on the same lesson. An upper elementary child on the same lesson joins them.
5. **Soft time:** the running list puts lessons with an adolescent into the turn first (in list order, while they fit, stepping around Kodesh and the class's blocks). Whatever doesn't fit flows on like any other lesson. Time in the turn that no adolescent lesson uses is free for the others.
6. **No holds for them:** a lone adolescent is never held for someone behind (she would lose half a week), and an upper child is never held for an adolescent.
7. **Whole class for now** cards and When ready (Language) don't include adolescents.
8. A guide's turn in the adolescent room no longer takes the morning from the upper children in Up next's halves, and the running list puts a lesson with any adolescent in it (a mixed group too) in that turn. Schedules itself is unchanged: its day view still puts only adolescents-only lessons in the turn, so a mixed group's card may still say it falls during the turn. Not changed here; say if it should be.

## The cut

Today's summary line counted "lessons outside the line" for the adolescents (`UpNextInput.otherLessons`). With the adolescents on the line their Math and Geometry plans are ordinary line plans; the count now covers only their lessons outside the line's subjects.

## Steps

- [x] Engine: adolescents on the line, Math and Geometry only, picked only on turn days; no holds; not in whole-class cards (`UpNextPlanner`, tests)
- [x] Loader: adolescents' records, strands and plans; turn days from Schedules (`UpNextLoader`)
- [x] Timing: adolescent lessons into the turn first (`UpNextTiming`, `UpNextTimingDays`, tests)
- [x] Week grid and Pick a strand: adolescents under the upper children, marked
- [x] Settings › Schedules: add the default turn on a tap
- [ ] Targeted tests and both compiles; push
