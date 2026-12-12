# Slim sidebar and the Garden look

> **Done 2026-12-12** (56c3c2244). Merged with review fixes; TestFlight 300000000064.
> In short: Six sidebar rows (Today, Up next, Work · Students, Lessons · Settings), the other screens moved to where they're used, a Whole class page in Students, a simpler Add on Today and Give a lesson on a child's page, and a warm Garden look.

Danny approved the redesign on 2026-12-12. Each part is its own commit so the finished parts can ship apart.

## 1. Sidebar and Go menu

- Mac and iPad sidebar: Today, Up next, Work · Students, Lessons · Settings (three untitled groups; the gaps are the groups). The iPhone's tabs are unchanged.
- Attendance stays a Today toolbar button. Meetings → a Meetings card on the child's page (next, last, Reschedule, Meet now) and Today's running order. Notes → the child's Notes and Whole class › Notes. Class Grid → Students › Whole class › Record. Calendar → Settings › School calendar. Schedules → Settings › Schedules. The Lessons & Work row is gone (its follow-ups open Up next or Work).
- Every removed row stays a `NavigationItem` alias with a `landing`, so saved windows and old links open the right place. Raw values unchanged.
- Go menu: Today ⌘1, Up next ⌘2, Work ⌘3 | Students ⌘4, Whole class ⌥⌘4, Lessons ⌘5 | Settings. Settings has no ⌘, there: the app menu's Settings… window already owns it.

## 2. Students › Whole class

- A "Whole class" row tops the Students list. The page's header is its toolbar: back to Students, "Whole class", the child count, Notes | Record.
- Notes: class and group notes (All / Whole class / Groups) beside Coming up (the school calendar's events, with Add an event). Add a note is in the toolbar on Notes only.
- Record: the Class Grid reworked. The area menu is the title ("● Math ⌄") with All marks / Ready beside it and the mark key on the right (Ready, Planned, Presented, Practicing, Mastered). Each strand is a summary row: a pill per child (lessons given, a check when done, a ring on her current strand, empty before she starts) and "n done"; it unfolds to its lessons. Unfold all · Fold all in the corner; areas open folded the first time. By Strand and its sheet are removed.
- Events are starred lines ("★ Field trip") of the day's school-calendar note (`CDDayPad`): no new data. The note's other lines stay free notes and are not events.

## 3. Today and the child's page

- Today's toolbar Add menu: Lesson, Meeting, Event, Note, with To-do, Work and Practice under More, and Up next's sheets. The day's events show with a star at the top of the running order.
- The child's page header has a meeting button ("Meeting Thu ⌄"): Monday to Friday of the school week, Skip this week, Save. Meetings are booked by day, so there are no times to pick.
- Give a lesson (on her page and the roster) opens one sheet: a search field, then her next lessons, one per strand she is on in Up next; a lesson unfolds to With, When and Notes; Cancel / Plan it / Record as given. When she already has an open plan for the lesson, that plan is the one planned or recorded, so no second plan is made.

## 4. Garden look

- Paper #FBF6EC (dark #1C1915) behind pages, sidebar #F3EBDB (dark #24201B, Mac), white cards (dark #2D2823), accent #C9562C (dark #F08A5D, the AccentColor asset). Ink #2B2620 / #F5EDE0 is defined (`Garden.ink`) but not forced on the whole window: a fixed text color would stop selected rows' text from turning white.
- SF Pro Rounded on the system text styles, pill-shaped buttons.
- Subject tints: Math, Geometry, Language, Geography, Biology, History (`Garden.Subject`), used wherever an area's color shows.
- All in `AppCore/Theme/GardenTheme.swift`, applied once on the main window.

## Not done, and why

- Meeting times: a booked meeting has a day, not a time, so the picker offers days only.
- Events sit at the top of the running order, not draggable among the lessons (they have no time of their own).
- The Give a lesson sheet records with the everyday choices (everyone on it had it); How It Went is still the lesson's own sheet.
- Leftover screens no sidebar row reaches any more (the old Meetings workflow, the unpinned Lessons & Work page) are not deleted yet.
- The Garden look is on the main window; the Mac's separate detail windows keep the system look.
- The paper shows through every list, form and text editor on a page (their own backgrounds are hidden); the iPad sidebar keeps the system look.
- Nothing was checked by eye on a device: compile checks and the focused tests only. [Check it on the Mac and iPad](tide://box/Areas/App%20Development/Cosmic%20Daybook/To%20do.md?text=Check%20the%20slim%20sidebar%2C%20Whole%20class%20page%2C%20Add%20menu%2C%20Give%20a%20lesson%20sheet%20and%20Garden%20look%20on%20the%20Mac%20and%20iPad).
