# Done for the morning

> **Working on it.**
> In short: Two buttons on Today, Done for the Morning and Done for the Day, move everything not yet given or held to this afternoon or to the next school day's morning, with one confirm sheet and Undo.

Danny, 2026-12-16: "I'd like a button that says I'm done for the morning and will push everything to the afternoon. Or done for the day and push everything to the next morning."

Branch `done-for-morning`. No schema change.

## What it does

**Done for the Morning** (today only, until the afternoon starts: the end of the class block that spans noon, lunch at 12:30, else noon):

- Every lesson in Today's Morning half that isn't given or started moves to the afternoon (its calendar slot moves to the afternoon half; a set morning time is cleared, since it must move). Every meeting in the morning that isn't held goes too: a pinned one is unpinned, so Today places it in the afternoon.
- The morning is marked over for Up next (`UpNextLedger.morningOver`, a day-scoped key, key-value only). Up next's running list then times nothing on today before noon, and Today's meetings are placed from noon. Before this a lesson moved to the afternoon (Or later › This Afternoon too) could still be timed at 10:40.
- The moved lessons go first in Up next's running order (`UpNextListOrder.reorder`), so they lead the afternoon, keeping their order and groups.
- Room is checked with Up next's own timing (`UpNextTiming.schedule`: blocks, Kodesh groups, held and pinned meetings, clean-up), time only. A moved lesson with no room before clean-up goes to the next school day's morning instead, first in line there. The sheet lists those.
- A child who would have two lessons this afternoon is named on the sheet (Danny's rule: warn and confirm). Moving anyway pins those lessons on Up next's list, which is how the list keeps a double Danny asked for (`UpNextHalfDayCheck`).

**Done for the Day** (today, any time):

- Every lesson and meeting not given, started or held today moves to the next school day (the school calendar's, skipping weekends, holidays and days off, as Pick a Day does), in the morning, first in Up next's order. Year-plan entries follow their lessons. Meetings lose their time there and Today places them (the cap of 3 held meetings a day still applies).
- Up next times the rest of that day around them. A child with two of these lessons gets the second in the afternoon by Up next's own rule; the sheet says so.
- The sheet offers "Move and Wrap Up" to open Wrap Up after; plain Move doesn't.

**Both:** one small sheet first ("Move 4 lessons and 1 meeting to this afternoon?", the list, what doesn't fit, any double lesson), then everything in one save, and a toast with Undo that puts back every plan, meeting, year-plan entry, the list order, pins and the morning mark.

## Where

- Mac: a toolbar menu beside Wrap Up whose title follows the time of day (Done for the Morning, then Done for the Day; both inside), and File › Done for the Morning (⌃⌘M) and Done for the Day (⌃⌘E).
- iPad and iPhone: at the bottom of Today's + menu (no room in the bar).

## Decisions

- The moves are ordinary plan date changes and ledger marks, the same writes Today's Tomorrow and drag make, so they work on every device. Nothing here adds Up next picks, so the Mac-only writer rule isn't touched.
- Lessons started and not yet given stay: they're under way.
- Meetings don't spill to tomorrow; when the afternoon is full, Today's placement says "No room" as it does today.
- What's on screen moves: under a level filter only the shown level's lessons move.
- Sample Class: the ledger always goes through `withRecords(in:)`, so it uses the Sample Class's own.

## A cut?

Nothing obvious goes. "Move them to tomorrow" for absent children stays (it moves children, not lessons).

## Progress

- [x] Morning mark read by the running list and meeting times
- [x] `TodayDoneFor`: what moves, room check, doubles, apply, undo
- [x] Sheet, Mac toolbar menu and menu items, iOS + menu
- [x] Tests (`TodayDoneForTests`, 8) and the related Today / Up next suites (75 in all) pass on iOS; iOS and Mac builds compile
- [ ] Merge and full suite in the shared pass; not checked by hand on a device yet
