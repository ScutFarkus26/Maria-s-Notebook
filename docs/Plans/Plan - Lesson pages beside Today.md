# Lesson pages beside Today

> **Working on it.**
> In short: Open pages on Today shows a lesson's PDF pages in Today's side panel (iPad and Mac), with a Full screen teaching view that has Given and Next lesson; the iPhone goes straight to the teaching view.

Danny asked (2026-12-08) for a fast way to open a lesson's write-up while giving it from Today, saw four mockups (canvas J73E5Y5finQMnoMkcaYbjr: A Beside, B Teaching, C Strip, D Binder) and picked both A and B. Branch `today-pages-panel`, off main 856a5b2b2.

## What changes

**A. Pages beside the day (iPad regular width, Mac).** A row's Open pages shows the lesson's pages (the one rule, `LessonPlanDocument`) as a PDF in Today's side panel, the same inspector the album page uses, instead of Quick Look (iPad) or Preview (Mac). The list and the row's Given stay in view.
- Header: the lesson name; "Remade album pages · page X of Y" (or the file's title); Other files (the lesson's other files, which open the old way); Print; Full screen; Close. The Mac's Other files menu also offers Open in Preview for the pages themselves.
- Another row's Open pages switches the panel to that lesson. The open row is tinted as selected.
- The panel is one inspector with the album page: `TodayPanel` (album page or lesson pages) replaces `albumPanelPage`, so opening one closes the other. On the Mac an open to-do still takes the inspector first.
- The file is held open while it shows: security-scoped access is started when the panel loads the file and stopped when it closes or switches, and an iCloud file is downloaded first (`UbiquitousFile.ensureLocal`). A late download for a lesson already switched away from is dropped. A file that can't be found shows the existing toast and the old message in the panel.
- Pages that aren't a PDF (a Pages document) open the old way.

**B. Teaching view (Full screen).** A full-screen cover on iPhone and iPad; a large sheet on the Mac (see Decisions).
- Top bar: ‹ Today, the lesson name, its place line (time · subject · strand place) when it has one, page X of Y, Other files, Print.
- The pages fill the middle.
- Bottom bar: the lesson's children (absent ones dimmed and struck through, as on the row), a large Given (the same Given sheet, built by the same `upNext.given(for:)` call), and "Next lesson: <name> ›", which moves to the next lesson in Today's order not yet recorded, with its pages, or "No pages yet" and Album page when it has none.
- iPhone (compact width): there's no panel, so Open pages goes straight to the teaching view.

## Decisions

- **Mac teaching view is a large sheet, not a window.** Given and Next lesson read Today's own view model (the order, who's absent, Up next's Given model) and the Given sheet must present over it. A separate window would need its own copy of that state and the right store (the Sample Class or the real notebook), which is where a window could go wrong. The brief allowed the sheet.
- **The Given sheet in the teaching view** is hosted by the teaching view itself: Today's sheet can't present while the cover is up. It is the same `GivenSheet` with the same model and reload.
- **Next lesson** is the first lesson after the current one in Today's agenda order that isn't recorded yet. Nothing after it: no Next button (it doesn't wrap round to skipped ones).
- **Next lesson keeps its place after Given.** A given lesson leaves Today's list for Done Today, so the teaching view remembers the order it came in with (`LessonPagesNext.stops`); the pages views find a given lesson in `todaysLessons`.
- **Other files** all open the old way, other PDFs included. Leaving Today and coming back starts the pages again at page 1.
- **Routing** (`LessonPagesRoute`): not a PDF → the old open; a PDF in compact width → teaching view; otherwise → the panel. Done Today's pages button and the presentation sheet keep the old open.
- No schema change, no backup change, no new MCP tool.

## Possible cut (standing rule)

Quick Look (iPad) and Preview (Mac) stop being the way a lesson's PDF pages open from Today. They stay for non-PDF pages and Other files, and Open in Preview stays in the Mac menu, so nothing is removed outright. Print Pages… is taken out of Today's row … menu and context menu (a follow-up on this branch, 2026-12-08), since the panel and the teaching view have Print. Print tomorrow's pages stays.

## Progress

- [x] Plan
- [x] Logic: route, next lesson, panel state (`Today/Pages/LessonPagesLogic.swift`), with tests
- [x] File holder (`LessonPagesFile`) and PDF view (`LessonPagesBody`)
- [x] A: the panel in Today's inspector (`LessonPagesPanel`, `TodayView+Pages.swift`), row tint, Other files
- [x] B: teaching view (`LessonTeachingView`), Given, Next lesson
- [x] New tests pass (`LessonPagesLogicTests`, 16); iOS and Mac compile; branch pushed
- [ ] Merge, full suite and both platform builds (the shared release pass)

Not checked on a device yet: the panel and the teaching view with real remade pages ([to do](tide://box/Areas/App%20Development/Cosmic%20Daybook/To%20do.md?text=After%20the%20lesson%20pages%20branch%20is%20installed%2C%20try%20Open%20pages%20on%20Today%3A%20the%20pages%20beside%20the%20day%20on%20the%20iPad%20and%20Mac%2C%20Full%20screen%20with%20Given%20and%20Next%20lesson%2C%20and%20the%20iPhone)).
