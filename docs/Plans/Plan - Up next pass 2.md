# Up next pass 2

> **Done 2026-12-12** (84af51f45).
> In short: Biology, Geography and History as one big group, the group waits for a not-ready child, practice and Present again checks before a lesson, keep together / apart, Groups cut, and two speed fixes.

Asked for by Danny on 2026-12-11 (over Remote Control, through the project's coordinator), after pass 1 ([Plan - Up next children first](<Plan - Up next children first.md>)). No schema change: everything new is an Up next mark (`CDUpNextMark`) or key-value entry. No merge or TestFlight until Danny's go.

## What changed and why

1. **Biology, Geography and History in the rotation, one big group.** Danny teaches them to the whole class; the app should see one large group. History is its own subject (his choice). The Whole class subject mode is gone (a saved one reads as In order); these three subjects are never split into even groups. A strand's "Whole class for now" card stays, and now counts as each child's lesson for its half day (the coordinator's answer, 2026-12-11). Old History picks stored under Biology or Geography read as History; nothing stored is rewritten. MCP `counts_as` is accepted and ignored.
2. **Not ready makes the group wait.** Marking a child Not ready before the lesson moves the whole lesson to the next school day with her in it, on her first two not-ready days on that lesson (`UpNextPlanner.groupWaitsDays`). From the third day the others go ahead without her. Next time, the card says "Check Naomi is ready for Long Division." on Today, the running list and the Start sheet.
3. **Practice before the next lesson.** Practice on the lesson before, in the same strand, that is still open and nobody has checked since it was given, or not in 7 days (`practiceStaleDays`), adds the same "Check … is ready" line. The practice itself is answered where it already was (Today's row, the Start sheet, the Given sheet), now with **Set aside** beside Done and Keep practicing (it closes the work as Incomplete).
4. **Present again / Struggling.** A quick note's Up next flag, Not ready's "Struggling: present it again", or MCP `present_again` brings the lesson back first in its subject for that child, even one she had, until it is given to her again. Its card says why.
5. **Keep together / keep apart.** Pairs set in Settings › Up next or MCP `keep_together`. Two kept apart are never in one group (the second waits for the lesson another day); when a lesson splits, children are swapped between even groups so apart pairs separate and together pairs join. Changes Danny makes by hand to the groups the morning write made are noted (`UpNext.swaps`); `keep_together` with no children lists them.
6. **Groups cut.** The Groups page, its sidebar row, ⌘7, menu command and links are gone; the old Groups row opens Up next. Ready groups stay (Today and the pickers use them).
7. **Speed.** Today's refresh builds the running list once; the student column shares one Up next plan per context until an input, the day, the settings or the ledger changes.
8. **Mac attendance panel** (Danny, 2026-12-12): the panel on Today shows the whole class, and unrolls down from the attendance bar and rolls back up into it.

## Progress

- [x] 1 Biology, Geography and History (a054a0c1e)
- [x] 7 Efficiency fixes merged (93ad72df2, 1cc157a0c)
- [x] 2 Not ready group wait (1c4e425f1)
- [x] 6 Groups cut merged (53382104a)
- [x] 3 Practice before the next lesson (18a028c83)
- [x] 4, 5 Present again; keep together / apart (6f8d29787)
- [x] 8 Mac attendance panel (503b5281c)
- [x] Projection rerun; a Biology, Geography or History lesson 3+ children are due for now goes first as one group (50e0b9fdd); full suite 5491 tests (one old expectation updated), iOS and Mac builds
- [x] Danny's go (2026-12-12): merged with efficiency-fixes, lessons-albums-fold and apple-27-guidelines on main 84af51f45; TestFlight 300000000063 iOS+Mac and Assistant 041, no group

## Not verified on a device

Nothing here has been looked at on the iPad or Mac yet; the shared pass's checks cover Today, Up next, the week grid and Settings › Up next.
