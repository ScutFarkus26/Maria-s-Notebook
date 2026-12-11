# Student page speed

> **Working on it.** Built on branch `student-page-speed`, not merged to main yet.
> In short: a child's page reads only her own records, runs the class's Up next line less often, and keeps the Learning tab's data when you switch tabs; nothing on the page looks or reads differently.

Approved by Danny on 2026-12-10 from a code review of the child's page. No schema change, no backup change, no change to layout or wording (a one-scroll redesign of the page comes later).

## What changed

1. **Notes › Meetings reads only her.** The tab fetched every work item and every presentation in the notebook and picked hers out, and worked out her work lists up to a dozen times each time it drew, a letter typed in one of its boxes included. Now it reads the work that names her (with the rows beside it that tell a classmate's copy from work she shares, the same ownership rule as before) and her presentations since her last meeting, once, and again only when work or a presentation changes, her last meeting or the Work Age setting moves, or the day turns (`MeetingWorkSnapshotHelper.snapshot(for:)`). Insights reads the work she owns, as before.
2. **The Up next card runs the class's line less.** The page re-ran the whole class's Up next line on any note, attendance mark or student change. Now a lesson planned, given or changed reloads her next lesson; a note or an attendance mark reads only the latest observation and this month's attendance. Her own mark for today still reloads her next lesson (an absent child isn't picked); a classmate's mark doesn't. Several changes arriving together run one reload. Not ready ran the line three times (to find today's card, again inside the take-off, and again in the page's reload), plus once more when the save came back as a change; now it runs twice: once to find the card and once in the page's reload. The take-off on Today is unchanged. Getting it to one run needs the day's Up next result shared between screens, which waits for the up-next-running-list branch.
3. **Working on cards don't fetch while drawing.** Her open work now brings its check-ins with it in the one fetch.
4. **One lesson-by-id read.** The page's four copies of "fetch these lessons by id" (the view model twice, the Overview loader, `StudentUpNext`) use `DataQueryService.fetchLessons(ids:)`. The page no longer filters her plans a second time after the fetch already kept only hers and only those not given; their order (plans with no day last) stays.
5. **Learning keeps its data across tab switches.** The loaded Learning tab now belongs to the page, so going to Overview or Notes and back shows what was read rather than reading her whole record again. A change while the tab is away, or a new day, marks it to read again on the next visit. Its read of given presentations now takes only hers from the store rather than every given presentation in the notebook.

## What was checked

- New tests in `StudentPageSpeedTests`: the Meetings read loads none of a classmate's work or presentations (counted in the context), work she shares with a classmate still counts as hers, and Not ready from the page doesn't run the line again after the change.
- The page's existing suites (`StudentDetailLoadScopeTests`, `StudentDetailWorkListTests`, `WorkOwnershipTests`, `UpNextTodayModelTests`, the meeting snapshot tests) and an iOS simulator build. The full suite and the Mac build are left to the shared pass that merges this branch.

## Left for later

- The Notes tab's observations still read again on every tab switch; only Learning is kept.
- Not ready runs the line twice, not once (see 2).
- A change to a child's details (level, enrollment) now refreshes only notes and attendance on her page, not her Up next; the next lesson change or a new day picks it up.
- Found in passing: `onPresentationDataChange` asserts that every entity it watches is one the sync history reports, and the page has watched `Note` and Learning `WorkCheckIn`, which aren't on that list, since the 2026-12-03 redesign. By the code, that check would stop a Debug build when the page opens (Release builds skip it; not tried), and edits to those two from another device don't reach an open page until something else changes. Not changed here.
