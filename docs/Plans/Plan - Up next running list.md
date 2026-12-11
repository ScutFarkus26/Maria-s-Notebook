# Up next as a running list

> **Working on it.** (started 2026-12-10 on branch `up-next-running-list`, off main 94b2af2e2)
> In short: Up next becomes its own page in the Plan group: one running list of lessons in priority order, whose times work themselves out from the day's start, Schedules' blocks and who is away, with Start and Given on the lesson, notes for Claude, and Today fed from the list. A TRIAL: nothing old is removed.

Status checklist at the bottom. This file is the handoff: a fresh session reads it and continues from the first unticked box.

Design (claude.ai, Danny's): plan https://claude.ai/artifact/VuU2XE7eWgpmryGTvPJy4B (his answers of Dec 10 at its end), mockups https://claude.ai/artifact/AXGnEDhPGXB3Q4yZ8Anm88 (rows 2-5: Up next list, sideways calendar, Children view, lesson page Start/Given, whole Today, Settings Schedules and Up next, iPad mini Start sheet / Today / Wrap-up / Up next, printed day sheet). Danny said go on 2026-12-10, 10:40 PM ET.

## What Danny gets

- **Up next gets its own page** in the Plan group, in the slot Lessons & Work holds now (Lessons & Work stays reachable during the trial).
- **One running list of lessons in priority order.** Claude sets the order; Danny drags to change it. A **pin** keeps a lesson where he put it.
- **List | Calendar | Children.** The calendar is a soft schedule worked out from the list, never a fixed plan. It scrolls sideways, days left to right, three days and the start of a fourth, with a Kodesh lane beside each day. Children shows each child's subjects and next lesson on the list.
- **Times move by themselves.** Lessons start at 8:45, each lasts 30 minutes, and they step around Kodesh, lunch (11:30-12:30), recess (12:30-1:00), quiet time (1:00-1:30), specials and any child who is out. If a child in a group is busy, the whole group moves.
- **Start and Given are on the lesson page.** Start asks who is there (with a work check: open work from earlier in the strand, Done / Keep practicing, and an absence choice: move the group, or give it without the child), shows "Started 9:22", and Undo Start puts it back. Times after a lesson wait until Given.
- **Time is the only limit.** No lesson starts after 3:15 (clean-up). A line shows where today probably ends; everything below it goes first tomorrow.
- **Quiet notes instead of questions** ("Addition started 9:22, so everything after moved 7 minutes").
- **Notes for Claude** are added in chat (MCP), shown in full on the Up next page and in Settings › Up next (read and delete), with an optional end date. Claude reorders right after a note and each morning.
- **Today** shows today's lessons from the running list, plus the next two as extras ("If there's time"); Wrap-up lists what goes first tomorrow.
- **Print a day sheet** with the day's lessons, times, groups and blocks.

## Limits

- No merge to main, no TestFlight, no CloudKit schema change. If a schema change looks needed, stop and ask.
- Quick compile check (iOS + Mac) and targeted tests for new code only; no full suite, no archive.
- Debug builds open the REAL notebook: never run the app against it. Pictures come from the Sample Class or fixtures (`ImageRenderer`).
- The old drag calendar, Ready, Brewing and Suggest stay in place (trial first).
- Designed for the iPad mini first, then iPad and Mac.

## Storage (no schema change)

Danny's day and the list's own facts live in Up next's ledger (`UpNextLedger`), as records (`CDUpNextMark`, schema 27, synced and backed up) and in iCloud key-value storage, under new keys added to `UpNextLedger.recordKeys`:

| Key | One entry is | Read as |
|---|---|---|
| `UpNext.dayTimes` | `stamp|day-or-*|start|cleanUp` | the newest entry per day; `*` is the standing default |
| `UpNext.lengths` | `stamp|lessonID|minutes` | the newest entry per lesson |
| `UpNext.listOrder` | `stamp|token,token,…` | the newest entry |
| `UpNext.pins` | `token` | a set |
| `UpNext.started` | `stamp|planID|startedAt` | the newest entry per plan; a cleared one is Undo Start |
| `UpNext.moved` | `day|token` | a group moved off that day |
| `UpNext.notes` | `id|added|ends|text` | a set |

A UpNextMark entry is its own identity and a cleared one leaves a tombstone, so every single-valued fact carries a stamp inside the entry; the reader takes the newest live entry and the writer clears the others (`UpNextLedger+RunningList`).

**An item's token** is `planID|lessonID|children`. It matches an item by plan id first, else by the lesson with the most children in common, so a pin or a place in the order survives the morning write turning a preview into a plan, and a child taken off a group.

Weekly blocks and one-day changes are Schedules' own (`TimetableBlock` with a weekday or `onDay`, `TimetableChange`), in "Our class" (a room lane). Lunch, recess and quiet time are added on a tap in Settings › Schedules ("Add lunch, recess and quiet time"), never by themselves, since two devices seeding at once would add them twice. The Daybook Assistant's Schedule tab shows them too.

## The timing rule

One pure function (`UpNextTiming`): the ordered items and the school days ahead (each resolved by `ScheduleDayResolver`, so cancels, Only This Day changes and one-offs apply) in, a start and end per item out. Nothing is saved; every device works it out the same way.

- Each day runs from its start (8:45) to clean-up (3:15): no lesson starts after clean-up. Today starts no earlier than now.
- Given lessons sit where they happened; a started lesson holds every lesson after it until Given (at least its length, longer while it runs on).
- The guide teaches one lesson at a time, in list order. A lesson steps past class blocks (lunch, recess, quiet time, specials), the guide's own turns, and any of its children's groups (Kodesh) or early pickups; the whole group moves.
- A group with a child absent, or moved off the day at Start, goes to the next school day; the others carry on.
- The first lesson that doesn't fit before clean-up ends the day ("Today probably ends here"); it and everything after go first on the next school day.
- When the next lesson waits only because one of its children is away (a Kodesh group), the earliest later lesson whose children are all free and that fits in the gap moves up into it, then the next while room is left. The waiting lesson still starts the moment its group is back (a lesson moves up only if it ends by then), a pinned lesson never moves up, and the list order itself doesn't change: only the times and the day's running order. A wait for lunch or another class block isn't a gap to fill.

## What it could cut (CLAUDE.md standing rule)

Nothing is removed during the trial. Afterwards, each only with Danny's OK: the week calendar's drag and drop, AM/PM balance, Move All Forward and Clear All; the Inbox's Ready and Brewing tabs; Suggest; the Language "ready" screen (its lessons already feed the list); the Up next strip's preview pieces. The earlier estimate is 8,000 to 9,000 lines, to be checked first. The Work page (the other half of Lessons & Work) is a separate, later step.

## Steps

1. Settings › Schedules: our class's weekly blocks and one-day changes, day start, clean-up, lesson length.
2. The timing rule, with thorough unit tests.
3. Lesson page: Start (who's here, work check, absence choice), "Started 9:22", Undo Start, Given.
4. The Up next page: running list, List | Calendar | Children, drag reorder, pins, the "today ends here" line, quiet notes, notes for Claude, Print day sheet.
5. Settings › Up next: notes for Claude.
6. MCP tools (Mac): today's start and clean-up, reorder and pin, lesson length, add and remove a note.
7. Today: today's lessons from the running list plus the next two as extras; Wrap-up lists what goes first tomorrow.
8. Push the branch; pictures in `docs/Pictures/Up next running list/`.

## Decisions made while building

- **A lesson may start at exactly clean-up (3:15)**; only one starting after it goes to the next day.
- **Gaps fill (changed 2026-12-11, Danny: "a later lesson should move up").** Was: no gap-filling. Now a later lesson with free children moves up into the gap a group at Kodesh leaves, only if it ends by the time the group is back; pinned lessons stay put; its quiet note says "Moved up while Toba is at Kodesh". Branch `up-next-fill-gaps`.
- **A child away for the rest of the day** (leaving early, a group that runs to clean-up) moves only her group to the next day; the day goes on for the others. A child absent all day does the same.
- **Lunch, recess and quiet time are added on a tap** ("Add lunch, recess and quiet time" in Settings › Schedules), never by themselves, so two devices can't add them twice.
- **Settings gained two categories**, Up next (the notes for Claude, then How Up next picks lessons, moved from School year) and Schedules (the school day, weekly blocks, one-day changes).
- **Start is on the lesson page only**, where every lesson already has a plan, so Start never makes a plan. "Not today" and "Move the group to tomorrow" both move the plan to the next school day (Today's own bump); "Give it without Maya" moves the children who aren't here onto the same lesson the next school day (Today's own absent move) and starts it for the rest.
- **Up next took Lessons & Work's place on the iPhone tab bar**; Lessons & Work stays in the Plan group for the trial.
- **On Today** the running list adds two sections after the lessons ("Up next times", "If there's time") and one in Wrap-up ("Tomorrow starts with"); the Today redesign's rows are untouched.
- **Claude's tools**: `set_day_times`, `arrange_up_next` (order, pins, lengths) and `notes_for_claude` (add, remove, list); `up_next` now ends with the running list and the notes. 66 tools.

## Progress

- [x] Branch made from main; plan committed (7975b0bbe)
- [x] 1 Settings › Schedules (ac1956f1e)
- [x] 2 Timing rule and tests (e2582c595)
- [x] 3 Start and Given on the lesson page (f0fd52feb)
- [x] 4 Up next page
- [x] 5 Settings › Up next (with step 1)
- [x] 6 MCP tools
- [x] 7 Today
- [x] 8 Branch pushed, pictures (drawn from the views on a made-up class, in docs/Pictures/Up next running list/)
