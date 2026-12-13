# Ready for tomorrow

> **Done 2026-12-13** (78573f8c4).
> In short: Today's 3 PM wrap-up grows its next-school-day section into "Ready for <day>" (the day by time, a run-through to read before leaving, the children getting ready, and an optional Print… menu), and one Wrap Up button opens it at any time.

Danny talked the idea out on 2026-12-13 ("a packet of all I need for the next day") and said "Build and send to TestFlight" at 5:21 PM ET. Design canvas: https://claude.ai/artifact/XCStAxefnFULj3dEiKS5RJ (Mac board = 3 PM wrap-up, iPad mini board, print pages).

## Danny's answers (2026-12-13)

1. One screen. Paper is an option for other teachers; he might print a page or two for an assistant or a substitute.
2. It lives in the 3 PM wrap-up and covers the next school day (Friday covers Monday).
3. A checklist to go through in his head, maybe checking a shelf. Nothing is given back to the app.
4. Keep the materials (the lesson's Materials field, hidden on screen until now, comes back).
5. Keep the slips, as an option somewhere.

Later the same evening (through the project's assistant): one **Wrap Up** button on Today (toolbar and File menu) opens the wrap-up early, any time of day; 3 PM still opens it by itself; the Teaching switch goes back. On a weekend or day off it opens "Ready for <day>" by itself. The old Print Tomorrow's Pages button goes; its job is Print… › Lesson Pages.

## What it shows

Title "Ready for Monday", subtitle "Mon, Dec 14 · 5 lessons · Kodesh · Book Club".

- **Run through before you go**
  - *Look over*: lessons with no write-up (Open Lesson), clashes (Up next's day check on that day's Schedules, plus a set time inside lunch, recess or quiet time; Move… opens the day picker on the plan), children Not yet or Almost from the ready check (one line each, with the reason), reminders (to-dos due or set for the day, overdue to-dos naming a child on the day's lessons, the day note, booked meetings, Calendar events).
  - *Check the shelf*: each lesson's materials in time order, each item once. Tapping a row fades it for that viewing only (view state, never saved). No materials anywhere: one quiet line.
- **The day**: absences known ahead, then Morning and Afternoon by time: lessons (nickname when set, children) and the class's blocks and the children's groups in gray; lessons with no time last.
- **Children getting ready**: each child's open practice and follow-up on the strand before her lesson that day ("Noa S · Fraction book", "Before Fractions, ~9:40"), then "Everyone else is ready."
- **Print…** (never needed): Day Sheet for an Assistant or Sub (no readiness or private notes), Slips for the Children (cut-apart, dashed), Lesson Pages (as the old button), Everything (day sheet, a set-out and getting-ready page, then per lesson a cover with time, children, ready line, materials, practice line, How did it go? boxes and note lines, followed by its pages).

On a wide window the three parts follow each other; on a narrow one (iPad mini, iPhone) a Run through / The day / Children switch shows one at a time, 44-pt targets.

## How it works

- `Today/Ready/ReadyForTomorrow.swift`: the one plain value every surface and print reads, and its pure rules (Look over order, shelf de-duplication, getting ready, slip words, block clashes). Tested in `ReadyForTomorrowTests`.
- `ReadyForTomorrow+Loading.swift`: the day is `NextDayPages.day(after:)`. The lessons are Up next's running list rows **for that date** (matched by date, not by index: on a day off the list starts at the next school day), joined with every plan on the calendar that day the list doesn't hold; with Up next off, the calendar alone. In the wrap-up the list comes from Today's own Up next model; elsewhere a read-only model (`writesPicks = false`, `looksAheadOnDaysOff = true`) so nothing is written; the Sample Class reads its own ledger. The lesson table is read once per load for the ready checks.
- `ReadyForTomorrowSections.swift` (the sections), `ReadyForTomorrowSheet.swift` (Wrap Up on a day off), `ReadyPrint.swift` (the four prints).
- `UpNextDaySheet.document(pages:)` is the day sheet's renderer made multi-page, shared by the prints; `UpNextDaySheetPage` takes a `dayIndex`. `NextDayPages.print(_:dayName:)` prints any lessons' pages.
- `Lessons/Detail/LessonMaterialsField.swift`: Materials, one per line, under the nickname on the lesson page. Claude's `update_lesson` and `create_lesson` already wrote materials; `find_lessons`' lines now show them when set.
- File › Wrap Up goes through the window's `WindowCreateRequests.wrapUp`, so it acts on the key window only.

## What it replaces (the cut)

- The wrap-up's "Next school day" list (`TomorrowPlan`) and the "Tomorrow starts with" section (`UpNextTodaySections` `.wrapUp`, `UpNextRunningList.firstTomorrow`): The day covers both.
- The Print Tomorrow's Pages toolbar button and File menu item: Wrap Up, and Print… › Lesson Pages.

No schema change, no backup change.

## Progress

- [x] The value, the loader, the sections, the sheet, the prints
- [x] Wrap Up button (Mac toolbar, iPhone/iPad toolbar) and File › Wrap Up
- [x] Materials on the lesson page; materials in Claude's lesson lines
- [x] Tests for the rules and Friday → Monday
- [x] Compile, focused tests, full iOS suite (5,510 tests pass), Mac build
- [x] Merge to main (78573f8c4), TestFlight 1.2 build 300000000070 iOS + Mac uploaded 2026-12-13, no group. Assistant unchanged, so no Assistant build.

## Not seen on screen

Danny was away, so the layout was checked in code and rendered pages only, not tapped through on a device.
