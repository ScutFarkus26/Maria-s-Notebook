# Board views

> **Working on it.** (built 2026-12-19 on branch `board-views`, off main fb1cc9a00; pushed, not merged)
> In short: four views from Danny's mockups: Up next's Calendar as day columns with an Away lane, a week view and Block time panel in Settings › Schedules, a Board on the Work page, and a Board by strand on Up next.

Design: canvas https://claude.ai/artifact/RAR2mzeVjYMMY8CNbdPUUd. Danny said "build them all" on 2026-12-18.

**Cut:** the Calendar's time-scaled boxes and its groups lane layout (`UpNextGroupsLaneLayout.swift`) are gone, and Settings › Schedules' separate "See the week's schedules" button moved into the page itself. Nothing else is removed.

## What was built

1. **Up next › Calendar as day columns.** Cards in time order, three days across with snapping, two columns and a day strip on narrow screens. Touching class blocks fold into one dashed line, meetings fold into one green line. Each day's header has a Done for the Day tick (today only, the same `TodayDoneFor` move and Undo as Today's), a fill bar, a fullness tag and a lesson count. After the tick, the lessons not given are crossed out with "N not given → moved to <day>". An Away toggle (`UpNext.calendarShowsAway`) shows a lane of children booked by other teachers or events. The guide's own time with a group is never in it. Done for the Day is now kept as an Up next mark (`UpNext.dayDone`), so Today's Done for the Day also ticks the Calendar and stops timing today in the List.
2. **Settings › Schedules.** The school day at the top, then the week as five day columns with each day's free lesson time. Block time opens a side panel on the Mac and a sheet on iPad and iPhone, with a sentence that updates itself. Schedules is now a full-page Settings category. **Left out: Every other week.** A weekly block stores only a weekday, and this build made no schema change. Some children needs a person to be with them ("With" picker), because Up next counts children as away only from a person's lane.
3. **Work › Board.** Open · Board · Chart · History. The columns are Just given (no completed check-in, given in the last 7 days), Working on it, Needs a check, and Done this week (closed since Monday, including Keep practicing and Set aside). The tick is the Done button's write (`WorkPageLog`). A card's menu moves it between columns. **Left out: drag.**
4. **Up next › Board by strand.** List · Board · Calendar · Children. One column per subject, strands in order, lessons in album order. Given this week is ticked and crossed out. A lesson is "Not given <day> → <new time>" when a child was marked Not ready on it, or when Done for the Day moved it off an earlier day this week.

## Status

- [x] Four features built and merged on `board-views`
- [x] Full iOS suite (5,819 tests) and the Mac build pass
- [ ] Danny checks the four views on the Mac, iPad and iPhone
- [ ] Danny decides to merge to main and roll out
