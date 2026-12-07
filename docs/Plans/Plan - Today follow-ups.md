# Today follow-ups

> **Done 2026-12-07** (cc98b76c7). On main after TestFlight 056 and Assistant 039 were made (from 1ad90f2ec), so in neither.
> In short: Today loses the "N children need a lesson" card, and Up next runs in the Sample Class with marks of its own that never reach My Class.


Danny's answers to the open questions in [Plan - One lesson list on Today](<Plan - One lesson list on Today.md>), 2026-12-06:

- Not ready and Not today stay on Up next's picks only ("Why would I put them on other lessons?").
- The day check stays as it is: conflicts are for children who are not available; two lessons in the same half is a warning he can ignore.
- The "N children need a lesson" card: "remove it". It counted every enrolled child with no lesson in seven school days, right under Up next saying most of them have one today, and it counted absent children.
- Up next in the Sample Class: "why not... put it on".

## 1. The "need a lesson" card goes

Removed: the card (`TodayView.DayCard.needsLesson` and its Lessons & Work destination), the count behind it (`TodayViewModel.needsLessonCount` and `TodayViewModel+DerivedCounts.swift`, with its change flag, stamp and one-year window floor, and `TodayView.reloadDerivedCounts`) and the tests of it. Restock is now the only day card. `StudentsViewModel.computeDaysSinceLastLessonCache` had no caller left in the app; it moved to the tests (`DaysSinceLastLessonTestHelpers.swift`), which use it to check every reader of the one rule agrees.

Kept: `DaysSinceLastLesson`, the one rule the roster, the child's page and Up next read; the retired `needsLesson` navigation alias (`NavigationItem`), which only sends an old saved screen to Lessons & Work. Nothing else read the card's count: no widget, Siri intent or Claude tool.

Up next already covers what the card said: its line puts first the children longest without any lesson, then longest without the subject (`UpNextEngine`), and the week grid's Days since and the weekly look show who is being missed.

The cut (CLAUDE.md): this is the cut.

## 2. Up next in the Sample Class

Up next was off in the Sample Class because its marks lived in iCloud key-value storage, which both classes share. Now:

- **Its own ledger.** `UpNextLedger.sampleClass` keeps the key-value half in a local defaults suite (`CosmicDaybook.SampleClass.UpNext`), never iCloud. The record half (`CDUpNextMark`, `CDStrandPick`) goes to the Sample Class's own store, a separate local SQLite file that never syncs.
- **One choke point.** Every reader and writer handed a context reaches the ledger through `withRecords(in:)` / `withPickRecords(in:)` with the context it works in. When that context belongs to the Sample Class's store (its coordinator is named `CoreDataStack.sampleClassroomCoordinatorName`), the ledger swaps to the sample suite whatever it was made as, so a path that still says `.synced` (the sweep, the writer) can't reach My Class's marks from the Sample Class.
- **Picks on every device.** The Sample Class's store is local to each device, so the iPhone and iPad add their own sample picks instead of waiting for the Mac.
- **Plans** are written into the context Today works in, which in the Sample Class is its own store.
- Settings' lesson marks (Not a lesson) follow the class Settings is opened in.
- Shared with My Class, as the school year is: Up next's settings (the daily limit, group sizes, subject modes). They are the guide's settings, not a classroom's records.

No schema change.

## Status

- [x] 1. Card removed, count code and tests removed (86b0412c0)
- [x] 2. Sample Class ledger, choke point, Today wiring, tests (62e98a32d)
- [x] 3. Docs, Tide row, full suites (2026-12-07, on the branch merged with main: Mac build clean; notebook 5,445, zone suites under GMT-0800 47, Assistant 690 on the iPhone SE iOS 26.5, all pass)
