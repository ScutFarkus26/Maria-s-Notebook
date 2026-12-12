# Cosmic Daybook: start here

The map of this app's documents. The three tables are built by `docs-index` from the
status line at the top of each plan in `Plans/`, so change a plan's status there and
run `docs-index`; edit only the Other documents section by hand.

## Not done yet

| Plan | What it is | Status | Date |
|---|---|---|---|
| [Plan - Apple 27 guidelines](<Plans/Plan - Apple 27 guidelines.md>) | fixes 1–9 from the iOS 27.3 / macOS 27.3 guidance report: text that follows Dynamic Type, one CloudKit event observer, the on-device Apple Intelligence features and Command Bar cut, concurrency tidied, labelled icon buttons, the 27 Document API, a safe iPad tab selection, and TipKit and old-build shims gone. | Working on it | 2026-12-11 |
| [Plan - Assistant Today tab](<Plans/Plan - Assistant Today tab.md>) | a Today tab in Daybook Assistant with the school day, today's events, early pickups, class notes and to-dos anyone can add and check off (with an optional nudge), "watch for" lines the guide shares, a tomorrow peek and dots on Attendance tiles, plus a Class notes section in the notebook's Today; schema 19, backup v41. | Not started | 2026-10-14 |
| [Plan - Daybook Assistant bug fixes](<Plans/Plan - Daybook Assistant bug fixes.md>) | Fixes for the ~50 findings of the 2026-10-04 Daybook Assistant bug hunt, in six phases. | Working on it | 2026-10-05 |
| [Plan - Debug builds open a fake notebook](<Plans/Plan - Debug builds open a fake notebook.md>) | Debug builds open a fake, local-only notebook; the real one only through the Real Notebook scheme. | Not started | 2026-10-04 |
| [Plan - Jewish school add-on](<Plans/Plan - Jewish school add-on.md>) | everything Jewish in Cosmic Daybook sits behind one synced "Jewish school" add-on switch, and Danny's own Montessori lessons get linked to the parshiyot and chagim ("Through a Jewish lens"), with adapted lessons, a This week card and sheet on Today, a Parsha year map, and Claude tools to read and set the links. | Working on it | — |
| [Plan - Lesson pages beside Today](<Plans/Plan - Lesson pages beside Today.md>) | Open pages on Today shows a lesson's PDF pages in Today's side panel (iPad and Mac), with a Full screen teaching view that has Given and Next lesson; the iPhone goes straight to the teaching view. | Working on it | — |
| [Plan - Lessons view A + Albums fold](<Plans/Plan - Lessons view A + Albums fold.md>) | the Lessons library gets Danny's "Option A" polish, and the Albums section folds into it: an album is read in a lesson's Original album tab and searched from the Lessons search field. | Working on it | — |
| [Plan - Library clean-up safely](<Plans/Plan - Library clean-up safely.md>) | the library clean-up (renames, merges, moves) is applied in small batches, each checked by a before-and-after count of every child's records, tried first on a copy of the notebook, with an exact undo; nothing is deleted. | Working on it | 2026-12-04 |
| [Plan - Names you set yourself](<Plans/Plan - Names you set yourself.md>) | A small shared list of each person's current name, set by that person, so the Assistant says "Danny" instead of "your guide" and a rename shows everywhere, old entries included. | Working on it | 2026-10-05 |
| [Plan - Practice and follow-up together](<Plans/Plan - Practice and follow-up together.md>) | on the Given sheet a child can have Practice and Follow-up both, each follow-up says "You set it" or "She chose", and the open-practice answer "Still going" reads "Keep practicing"; no schema change. | Working on it | — |
| [Plan - Restock](<Plans/Plan - Restock.md>) | Supplies and orders as one page, shared with the Daybook Assistant; shipped to TestFlight, device checks open. | Working on it | 2026-10-03 |
| [Plan - Schedules](<Plans/Plan - Schedules.md>) | one Schedules page in the notebook and a read-only Schedule tab in the Daybook Assistant, showing our class's day, the adolescent room's day with whose turn each block is, Danny's planned lessons, and Morah Devora's schedule, with changes for one day. | Working on it | 2026-10-23 |
| [Plan - School year separation](<Plans/Plan - School year separation.md>) | A school-year lens across the app; reports, exports and the activity stamp were never built. | Working on it | 2026-09-30 |
| [Plan - Student page speed](<Plans/Plan - Student page speed.md>) | a child's page reads only her own records, runs the class's Up next line less often, and keeps the Learning tab's data when you switch tabs; nothing on the page looks or reads differently. | Working on it | — |
| [Plan - Sync and backup redesign](<Plans/Plan - Sync and backup redesign.md>) | Settings › Sync and backup becomes one plain grouped form (a status line, iCloud, Backups, one Advanced link), with a two-step restore sheet and an Advanced screen for everything rare; approved by Danny ("Love it. Apply all", 2026-12-04). | Working on it | 2026-12-04 |
| [Plan - Up next lesson line](<Plans/Plan - Up next lesson line.md>) | an "Up next" line on Today that picks each school day's lessons by itself, rotating each upper elementary child through Math, Geometry, Language, Biology and Geography, so Danny stops dragging cards onto the week calendar. A TRIAL: nothing is removed. | Working on it | 2026-11-28 |
| [Plan - Up next running list](<Plans/Plan - Up next running list.md>) | Up next becomes its own page in the Plan group: one running list of lessons in priority order, whose times work themselves out from the day's start, Schedules' blocks and who is away, with Start and Given on the lesson, notes for Claude, and Today fed from the list. A TRIAL: nothing old is removed. | Working on it | 2026-12-10 |
| [Plan - Who made a change](<Plans/Plan - Who made a change.md>) | Save each device's real CloudKit ID instead of the shared stand-in, show who added something only when it isn't you, and make the office run a plain errand list (what, how urgent, where it goes). | Working on it | 2026-10-05 |
| [Plan - Widgets and Control Center](<Plans/Plan - Widgets and Control Center.md>) | Widgets and Control Center recipe; no widget target exists yet. | Not started | 2026-09-30 |
| [Plan - Work page](<Plans/Plan - Work page.md>) | one Work page in Plan › Lessons & Work, for iPad mini first, that lists each child's open work with three plain buttons, clears out the old work from September and October, and gives reports, projects and book clubs stages and a "+ New" sheet. | Working on it | — |
| [Plan - macOS Human Interface Guidelines](<Plans/Plan - macOS Human Interface Guidelines.md>) | Making the Mac app follow Apple's Mac design guidelines; phase 4 and sweeps are still open. | Working on it | 2026-09-30 |

## Done

| Plan | What it is | Status | Date |
|---|---|---|---|
| [Plan - Up next pass 2](<Plans/Plan - Up next pass 2.md>) | Biology, Geography and History as one big group, the group waits for a not-ready child, practice and Present again checks before a lesson, keep together / apart, Groups cut, and two speed fixes. | Done (84af51f45) | 2026-12-12 |
| [Plan - Slim sidebar and Garden](<Plans/Plan - Slim sidebar and Garden.md>) | Six sidebar rows (Today, Up next, Work · Students, Lessons · Settings), the other screens moved to where they're used, a Whole class page in Students, a simpler Add on Today and Give a lesson on a child's page, and a warm Garden look. | Done (56c3c2244) | 2026-12-12 |
| [Plan - Up next children first](<Plans/Plan - Up next children first.md>) | Up next serves the child who has waited longest, makes even groups, keeps one lesson per child per half day, and drops the five-day wait in a strand. | Done (230095459) | 2026-12-11 |
| [Plan - Adolescents in Up next](<Plans/Plan - Adolescents in Up next.md>) | the six adolescents join Up next for Math and Geometry, on strands like everyone else, with their lessons going first into Danny's adolescent time (Tuesday and Thursday 10:15–11:00 by default) and flowing like any other lesson when they don't fit. | Done (230095459) | 2026-12-11 |
| [Plan - Today in two halves](<Plans/Plan - Today in two halves.md>) | Today's lessons split into Morning and Afternoon under one "Needs you" card, the rest folds into three "Also today" lines, attendance becomes a toolbar button on iPad, and from 3 PM Today turns into a wrap-up page. | Done (f1ad132ab) | 2026-12-10 |
| [Plan - Take out Restock](<Plans/Plan - Take out Restock.md>) | take Restock (staples, office run, order list) out of Cosmic Daybook and the Daybook Assistant, keeping every record it holds. | Done (d124b9b18) | 2026-12-10 |
| [Plan - Today follow-ups](<Plans/Plan - Today follow-ups.md>) | Today loses the "N children need a lesson" card, and Up next runs in the Sample Class with marks of its own that never reach My Class. | Done (cc98b76c7) | 2026-12-07 |
| [Plan - Meeting rhythm and work chart](<Plans/Plan - Meeting rhythm and work chart.md>) | each child gets a meeting rhythm on her own record (schema 28), shown on the roster, Today and to Claude, and the Given sheet gets Practice and Follow-up back, with a work chart in Children Working that shows every child's open practice and follow-ups. | Done (42115d6e4) | 2026-12-07 |
| [Plan - Students essentials](<Plans/Plan - Students essentials.md>) | The Students roster and the child's page cut down to what Danny uses every day: six roster columns, one header, three tabs (Overview, Learning, Notes), and about 4,900 fewer lines of app code. | Done (d6251e662) | 2026-12-04 |
| [Plan - One lesson list on Today](<Plans/Plan - One lesson list on Today.md>) | Today draws each lesson once, in the Lessons list, with the useful parts of the Up next cards moved onto its rows; Up next shrinks to a strip of notices and buttons above the list. | Done (d6251e662) | 2026-12-04 |
| [Plan - Library essentials](<Plans/Plan - Library essentials.md>) | the lesson library cut to its essentials: remade pages open where Danny teaches and print, library checks, strands as real records, the old pages slot / album guesser / AI planner / Parsha-in-the-library retired, a pages-first library screen, cultural strands children ask for, and a Class Grid by strand. | Done (d6251e662) | 2026-12-04 |
| [Plan - Lessons essentials](<Plans/Plan - Lessons essentials.md>) | one way to record a lesson as given, one Given sheet everywhere, Given on every Today row, an end-of-day sweep that never closes a plan for you, Next up kept undated, a weekly look at who is being missed, and one shared next-lesson rule. | Done (d6251e662) | 2026-12-04 |
| [Plan - Assistant audit fixes 1-5](<Plans/Plan - Assistant audit fixes 1-5.md>) | Nine fixes from the Daybook Assistant audit of 2026-12-04 (sends that never reach ParentLocker, one big button, a 10-second Undo, real buttons, a school-day override, frosted notices, wording, tests by feature, and Settings), merged to main. | Done (80fe9a4a6) | 2026-12-04 |
| [Plan - Lighter and finished 2026-11](<Plans/Plan - Lighter and finished 2026-11.md>) | make the app do less work at launch, finish the half-done fixes from the domain-logic and state-layer reviews, remove code nothing uses, clean up attachment files and old worktrees, and keep every feature. | Done (409254283) | 2026-11-28 |
| [Plan - State layer fixes 2026-11](<Plans/Plan - State layer fixes 2026-11.md>) | fix the review's seven bugs and four "also found" problems in the view models and screen models, make its ten safe improvements, then push main and upload Cosmic Daybook to TestFlight. | Done (5332596cb) | 2026-11-23 |
| [Plan - Tide list clean-up 2026-11](<Plans/Plan - Tide list clean-up 2026-11.md>) | Build the eleven code rows that still apply, check all 309 rows against today's code, close the ones that are done or obsolete, and send the result to TestFlight. | Done (efc35f113) | 2026-11-22 |
| [Plan - Cut unused features and close the lesson loop](<Plans/Plan - Cut unused features and close the lesson loop.md>) | take out fourteen features Danny doesn't use (keeping all their data), and make the lesson loop close itself: a quick note at the lesson, a 3:45 chat that asks what happened to the day's lessons, and practice that comes back before the next lesson. | Done (02e1eea2d) | 2026-11-22 |
| [Plan - Domain logic fixes](<Plans/Plan - Domain logic fixes.md>) | fix all 25 findings and the 20 smaller ones from the 2026-11-20 domain-logic review, in nine phases plus a final check, with one schema bump (25, backup format 47) that touches both stores. | Done (4d5eb1c9c) | 2026-11-21 |
| [Plan - Next lesson row when presenting](<Plans/Plan - Next lesson row when presenting.md>) | when a child is marked Ready for next in the present-a-lesson sheet, a "Next lesson" row shows where the next lesson will go (the Inbox by default) and lets you put it on a day, with an optional start time, before you press Done. | Done | 2026-11-11 |
| [Plan - Lesson times on cards](<Plans/Plan - Lesson times on cards.md>) | a scheduled lesson can be given a start time from a chip on its card, and the time stays with it, shows on its sheet and on Today, and survives moves. | Done (879808eb0) | 2026-11-11 |
| [Plan - Co-teacher times when scheduling](<Plans/Plan - Co-teacher times when scheduling.md>) | when Danny gives a lesson a time, the app shows which of its children are away with a co-teacher then, suggests times when everyone is free, and marks a clashing card; the Schedules sheet gets an end time and a field for typing names. | Done (4b0d8d555) | 2026-11-11 |
| [Plan - Brewing mark in the Class Grid](<Plans/Plan - Brewing mark in the Class Grid.md>) | a cell Danny planned from the Class Grid shows a Brewing mark (the orange Planned ring with the grey Not yet dot inside) when its Inbox lesson sits under Brewing, and its card says what it is waiting on, so the grid and the Inbox agree. | Done (13e1477eb) | 2026-11-10 |
| [Plan - Daybook Assistant bug hunt 2026-11-06 fixes](<Plans/Plan - Daybook Assistant bug hunt 2026-11-06 fixes.md>) | all 20 findings of that hunt get fixed in three parallel phases (Close Arrival, Siri and the front desk; sync; the Schedule tab and waste). A final phase then combines them, reviews, runs every suite, pushes main and uploads an Assistant build to TestFlight without adding it to a group. | Done | 2026-11-07 |
| [Plan - ParentLocker in the Assistant bug hunt 2026-11-05 fixes](<Plans/Plan - ParentLocker in the Assistant bug hunt 2026-11-05 fixes.md>) | fix all 25 findings in how the Assistant (and the notebook, through the shared engine) updates ParentLocker attendance, so a class on bad Wi-Fi always goes and is recorded, then land on main and, once schema 24 is in CloudKit Production, send both apps to TestFlight. | Done (183ce64d9) | 2026-11-06 |
| [Plan - Simplify the app, round two](<Plans/Plan - Simplify the app, round two.md>) | one to-do list (Tide), the kept-but-empty features made cheap rather than deleted, about 60 Claude tools instead of 97, Settings as a list, the backup finished as one table, two template kinds instead of four, and the device-check backlog worked down and then capped, without touching the core loop (lesson, work, check-in, readiness, Class Grid). | Done (a62c46d4b) | 2026-11-05 |
| [Plan - Retire the track entities](<Plans/Plan - Retire the track entities.md>) | Track, TrackStep, SequenceTrack and StudentTrackEnrollment are an older, stored copy of what the lesson sequences, the Year Plan and LessonSequenceSettings now carry; stop writing them, show the same cards from the presentation record, then drop the four entities and the trackID columns. | Done (afcf5daa) | 2026-11-04 |
| [Plan - Lesson file attachments](<Plans/Plan - Lesson file attachments.md>) | Claude can attach a PDF to a lesson through the cosmic-daybook connector, and Danny opens it in Quick Look from the lesson on the Mac and, after sync, on the iPad. | Done (0b533718) | 2026-11-04 |
| [Plan - Daybook Assistant bugs and efficiency 2026-11-03 fixes](<Plans/Plan - Daybook Assistant bugs and efficiency 2026-11-03 fixes.md>) | fix every finding without changing what the Assistant does or how it looks, with five fix agents in their own worktrees, each owning its files, then merge, build the Assistant and the notebook, run the whole Assistant suite once, and land it. | Done (9038f7525) | 2026-11-04 |
| [Plan - Bug hunt 2026-11-03 fixes](<Plans/Plan - Bug hunt 2026-11-03 fixes.md>) | fix every finding with nine fix agents in rolling slots of at most three, each owning its own files and writing a failing test first, then a cold review of the combined work, a fix round with fresh small agents, both whole suites, and land it on main without rolling out. | Done (1c9a0299) | 2026-11-04 |
| [Plan - Sync, sharing and backup fixes 2026-11](<Plans/Plan - Sync, sharing and backup fixes 2026-11.md>) | fix all 59 findings of the 2026-11-02 sync, sharing, Core Data, migrations and backups hunt in seven parallel fix agents, review the combined work cold, and land it on main. | Done (4180d0aa) | 2026-11-03 |
| [Plan - Scheduled pane on hold and a schedule switcher in the Assistant](<Plans/Plan - Scheduled pane on hold and a schedule switcher in the Assistant.md>) | take the Scheduled pane under Lessons & Work out of the code and keep it at a git tag so it can be brought back or read, and give Daybook Assistant's Schedule tab a switcher between the four schedules in place of the mixed list. | Done | 2026-11-01 |
| [Plan - Reports and to-dos in meetings](<Plans/Plan - Reports and to-dos in meetings.md>) | a child's reports get five stages, ending with presenting to the class, and are tracked as report work on the meeting's left column, on a new Reports view in Lessons & Work, and on Today on the day she presents. The meeting's right column gets a For Me to Do section for your own to-dos about her. | Done (a7e23c1d) | 2026-10-30 |
| [Plan - Meeting work card choices](<Plans/Plan - Meeting work card choices.md>) | the meeting's work card asks "keep going or finished?" in one row and "Mastered, Re-present or Rest" in another, and Ready for Next becomes an on/off add-on that goes with any of them except Re-present. | Done (5631aeef) | 2026-10-30 |
| [Plan - Hebrew birthdays](<Plans/Plan - Hebrew birthdays.md>) | each child's page shows their Hebrew birthday in English and Hebrew, worked out from their date of birth and a new "Born after sunset" switch, and it also appears in the roster table, Birthdays This Week and the MCP student list. | Done (4b37da8b) | 2026-10-25 |
| [Plan - Daybook Assistant bug hunt 2026-10-20 fixes](<Plans/Plan - Daybook Assistant bug hunt 2026-10-20 fixes.md>) | fix every finding with five fix agents (at most three at once), each owning its own files, review the combined work, fix what the reviews find, land it on main, and send the Daybook Assistant to the Assistants TestFlight group by morning. | Done (5533235a) | 2026-10-20 |
| [Plan - Simplify the app](<Plans/Plan - Simplify the app.md>) | fewer, fuller screens (one class grid, Logs folded into the screens it repeats, one Library, one Clubs & Projects), two levels of readiness, one day note, a to-do list shared with Tide, no Ask AI, and a six-group sidebar, without losing anything Danny uses. | Done (b4141b4a) | 2026-10-19 |
| [Plan - Bug hunt 2026-10-17 fixes](<Plans/Plan - Bug hunt 2026-10-17 fixes.md>) | fix every finding with eight fix agents in rolling slots of at most three, each owning its own files, then four reviews, fix what they find with fresh small agents or the main session, and land it on main without rolling out. | Done (91e3c447) | 2026-10-18 |
| [Plan - Assistant sending on weak networks](<Plans/Plan - Assistant sending on weak networks.md>) | the Assistant's marks sometimes sit on her phone for minutes, because nothing notices the network coming back, locking the phone doesn't retry waiting marks, and a weak link stalls sending; five fixes make it retry at the right moments and say plainly when it's offline. | Done (ca072a6d) | 2026-10-16 |
| [Plan - Lessons and Work changes 2026-10-13](<Plans/Plan - Lessons and Work changes 2026-10-13.md>) | a tidier student picker, a three-day Scheduled strip, a Finished work status, a steady sync dot, moving children between groups, "work to show first" before a lesson, and Move All Forward / Clear All that handle every open check-in. | Done (db2b9d39) | 2026-10-14 |
| [Plan - ParentLocker bug hunt afternoon fixes](<Plans/Plan - ParentLocker bug hunt afternoon fixes.md>) | the main session adds the shared hooks as placeholders, then four agents in their own worktrees fix the 23 findings, each with a test that fails first. Then a review, full builds and both whole suites, and it lands on main. TestFlight stays on hold until Danny says go. | Done (020ef75b) | 2026-10-13 |
| [Plan - ParentLocker bug check fixes](<Plans/Plan - ParentLocker bug check fixes.md>) | three agents in their own worktrees fix the 19 findings, each with a test that fails first. Then one review, full builds and both whole suites, and it lands on main. Then the parent plan's Phase 9: Production schema, close-out, TestFlight. | Done (3ba3c2f8) | 2026-10-13 |
| [Plan - ParentLocker attendance](<Plans/Plan - ParentLocker attendance.md>) | Close Arrival sends the class's attendance from the notebook or the Daybook Assistant to the school's ParentLocker site, every later change follows within seconds, through each person's own ParentLocker sign-in, made once and kept privately in their iCloud Keychain; the front-desk email stays as a choice in Settings. | Done (300000000018) | 2026-10-13 |
| [Plan - Bug hunt 2026-10-12 fixes](<Plans/Plan - Bug hunt 2026-10-12 fixes.md>) | fix every finding with nine fix agents in rolling waves of at most four, each owning its own files, then three reviews, fix what they find with fresh small agents, and land it on main without rolling out. | Done (ba5c5e15) | 2026-10-12 |
| [Plan - Name list freeze fix](<Plans/Plan - Name list freeze fix.md>) | stop the name list from asking iCloud questions on the main thread, which froze the app until iOS killed it. | Done (59cdbcc9) | 2026-10-11 |
| [Plan - Bug hunt 2026-10-11 fixes](<Plans/Plan - Bug hunt 2026-10-11 fixes.md>) | fix every finding with nine fix agents in rolling waves of at most four, each owning its own files, then review the combined change, fix what the review finds with fresh small agents, and land it on main without rolling out. | Done (a031f7ab) | 2026-10-11 |
| [Plan - Bug hunt 2026-10-10 fixes](<Plans/Plan - Bug hunt 2026-10-10 fixes.md>) | fix every finding with thirteen fix agents in rolling waves of at most four, sweep out the dead code, review the combined change, and land it on main without rolling out. | Done (50562549) | 2026-10-10 |
| [Plan - Bug hunt 2026-10-09 fixes](<Plans/Plan - Bug hunt 2026-10-09 fixes.md>) | fix all 26 findings in six parallel fix agents over two waves, review the combined change, and land it on main without rolling out. | Done (edcfb352) | 2026-10-10 |
| [Plan - Assistant battery and heat check](<Plans/Plan - Assistant battery and heat check.md>) | Audit and measure the Daybook Assistant for battery, memory and heat, report what it costs while open and while closed, then fix the items Danny picks. | Done (320cca91) | 2026-10-10 |
| [Plan - Re-present and Ready for Next in meetings](<Plans/Plan - Re-present and Ready for Next in meetings.md>) | review the two new meeting buttons, look at them on the iPhone and iPad simulators, then merge them to main. | Done (a8e7dd98) | 2026-10-07 |
| [Plan - Sync and sharing fixes](<Plans/Plan - Sync and sharing fixes.md>) | fix every finding of the 2026-10-05 sync and sharing bug hunt in six parallel agents, add who-changed-it to staple history (schema 17), and land it all on main. | Done (90aedef9) | 2026-10-06 |
| [Plan - Data model and launch repair fixes](<Plans/Plan - Data model and launch repair fixes.md>) | Fix all 64 findings of that hunt, each behavior fix with a regression test, in six agent phases run in two parallel waves, then restore from the error screen, off-main store loading, a review and one squash onto main. | Done (0ab967ff) | 2026-10-06 |
| [Plan - Add a check-in to existing work](<Plans/Plan - Add a check-in to existing work.md>) | `update_work` gets `add_check_in_on` / `add_check_in_purpose` / `add_check_in_for_this_child_only`, so a check-in can be scheduled on work that already exists. | Done (205bfdd2) | 2026-10-06 |
| [Plan - iPad Sample Class banner overlap](<Plans/Plan - iPad Sample Class banner overlap.md>) | iPad: the class and year control no longer covers Return to My Class. | Done (62682481) | 2026-10-03 |
| [Plan - Plain English messages](<Plans/Plan - Plain English messages.md>) | Every message the apps show says what happened and what to do. | Done (9503d7f2) | 2026-10-03 |
| [Plan - Groups page simulator check](<Plans/Plan - Groups page simulator check.md>) | Simulator check of the Groups page on iPad and iPhone, with three layout fixes. | Done (b0c2a6f0) | 2026-10-03 |
| [Plan - Groups page](<Plans/Plan - Groups page.md>) | A Groups page replacing the Group Planner. | Done (158c2bce) | 2026-10-03 |
| [Plan - Today redesign](<Plans/Plan - Today redesign.md>) | Today redesign: inspector, Meetings, Gone quiet, linked todos. | Done (c2430056) | 2026-10-02 |
| [Plan - Class checklist redesign](<Plans/Plan - Class checklist redesign.md>) | Class checklist grid: mastery marks, cell card, Ready lens. | Done (95606c42) | 2026-10-02 |
| [Plan - Students workspace redesign](<Plans/Plan - Students workspace redesign.md>) | Students as a calm workspace: signals, class at a glance, Mac scope bar. | Done (7431c30c) | 2026-10-01 |
| [Plan - Present a lesson](<Plans/Plan - Present a lesson.md>) | Present a lesson: one sheet, three beats, and its validation checklist. | Done (6948166c) | 2026-10-01 |
| [Plan - Logic-break sweep](<Plans/Plan - Logic-break sweep.md>) | Whole-app logic-break sweep and its fix order. | Done (81e8f4cb) | 2026-09-30 |
| [Plan - Daybook Assistant 20 fixes](<Plans/Plan - Daybook Assistant 20 fixes.md>) | Twenty fixes to the Daybook Assistant from the top-25 review. | Done (944eb2c5) | 2026-09-29 |
| [Plan - Design system migration](<Plans/Plan - Design system migration.md>) | Corner-radius tokens and surface modifiers recipe. | Done (353485ec) | 2026-09-22 |
| [Plan - Roster and lesson catalog migration](<Plans/Plan - Roster and lesson catalog migration.md>) | The roster and lesson-catalog stores replace per-view student fetches. | Done (8e2f7c04) | 2026-09-21 |
| [Plan - Energy and heat](<Plans/Plan - Energy and heat.md>) | Five phases cutting sync and maintenance heat and battery use. | Done (e83bace9) | 2026-09-10 |
| [Plan - Build and launch speed](<Plans/Plan - Build and launch speed.md>) | Build and launch speed: phases 0-4 on main, the rest measured and deferred. | Done (251ec634) | 2026-09-04 |
| [Plan - Swift 6.2 main-actor default](<Plans/Plan - Swift 6.2 main-actor default.md>) | Adopting main-actor default isolation. | Done (7c79d42c) | 2026-09-03 |
| [Plan - Repository organization](<Plans/Plan - Repository organization.md>) | Incremental repository reorganization log. | Done (43d75271) | 2026-07-10 |
| [Plan - Siri and Apple Intelligence](<Plans/Plan - Siri and Apple Intelligence.md>) | Siri and Apple Intelligence: nine of ten items; the tenth is the widgets plan. | Done (92d0226a) | 2026-06-25 |
| [Plan - Lesson recall and retention](<Plans/Plan - Lesson recall and retention.md>) | Lesson recall and retention checks, first version. | Done (c946ee20) | 2026-06-25 |
| [Plan - iCloud preference sync](<Plans/Plan - iCloud preference sync.md>) | Preferences sync across devices through iCloud key-value storage. | Done (8483b90e) | 2026-02-23 |

## Won't do

None.

## Other documents

<!-- other-documents:start -->
Cosmic Daybook (the notebook app for macOS, iPad and iPhone) and the Daybook Assistant (the attendance and Restock app for the assistants) share this repo and these docs. The Daybook Assistant has no docs of its own under `Daybook Assistant/`; its plans live in Plans. Anything Danny has to do is in Tide (`~/Documents/My Documents/Areas/App Development/Cosmic Daybook/TODO.md` and `~/Documents/My Documents/Areas/App Development/Daybook Assistant/TODO.md`). Old paths are listed in [Old names](<Old names.md>).

### Which app each plan is for

- **Cosmic Daybook:** every plan not listed in the next two lines.
- **Daybook Assistant:** [Daybook Assistant 20 fixes](<Plans/Plan - Daybook Assistant 20 fixes.md>) and [Daybook Assistant bug fixes](<Plans/Plan - Daybook Assistant bug fixes.md>).
- **Both apps:** [Logic-break sweep](<Plans/Plan - Logic-break sweep.md>), [Plain English messages](<Plans/Plan - Plain English messages.md>) and [Restock](<Plans/Plan - Restock.md>).

### Documents

- [Progress](<Progress.md>): the repo copy of the build board (Production move, Assistant improvements, logic-break sweep, Plain English). Covers both apps.
- [Technical notes](<Technical notes/>): how the app is built and the rules for changing it.
  - [ARCHITECTURE](<Technical notes/ARCHITECTURE.md>): app lifecycle, navigation, layers, concurrency.
  - [DATA_MODELS](<Technical notes/DATA_MODELS.md>): entities, patterns and integrity rules.
  - [AI](<Technical notes/AI.md>): how the AI features are built and extended.
  - [ALBUMS](<Technical notes/ALBUMS.md>): teaching-album PDFs, rules and notes.
  - [BACKUP_SYSTEM](<Technical notes/BACKUP_SYSTEM.md>): backup format, restore, and the rules for changing it.
  - [CoreDataLogging](<Technical notes/CoreDataLogging.md>): silencing Core Data and SQLite debug logging.
  - [LESSON_PRESENTATION_WORK_INTEGRATION](<Technical notes/LESSON_PRESENTATION_WORK_INTEGRATION.md>): how lessons, presentations and work connect.
  - [MCP_SERVER](<Technical notes/MCP_SERVER.md>): the Claude Desktop MCP server: design, tools, rules.
  - [PrivateCloudCompute](<Technical notes/PrivateCloudCompute.md>): using Apple's server model for long drafts.
  - [Work_Models_Best_Practices](<Technical notes/Work_Models_Best_Practices.md>): best practices for the work models.
  - Shared with the Daybook Assistant: [BUILD_SETTINGS](<Technical notes/BUILD_SETTINGS.md>) (build settings and why), [CLOUDKIT_GUIDE](<Technical notes/CloudKit/CLOUDKIT_GUIDE.md>) (sync, sharing, persistent history, and the rules), [FEATURE_OWNERSHIP](<Technical notes/FEATURE_OWNERSHIP.md>) (where code belongs by feature), [RESTOCK](<Technical notes/RESTOCK.md>) (supplies and orders rules) and [SIRI](<Technical notes/SIRI.md>) (Siri and App Intents: rules and notes).
- [Decision records](<Technical notes/Decision records/README.md>): the architecture decision records.
  - [ADR-001](<Technical notes/Decision records/ADR-001-swiftdata-enum-pattern.md>): Core Data enum raw-value pattern (accepted 2025-11).
  - [ADR-003](<Technical notes/Decision records/ADR-003-repository-pattern.md>): when to use repositories versus `@FetchRequest` (accepted 2026-01).
  - [ADR-004](<Technical notes/Decision records/ADR-004-dependency-injection.md>): dependency injection through `AppDependencies` (accepted 2026-02).
- [Performance baselines](<Technical notes/Performance baselines/>): 16 dated performance measurements (2026-09-04 to 2026-09-29): clean build, launch, energy waves, build-speed levers. Covers both apps.
- [Reviews](<Reviews/>): [2026-10-02](<Reviews/Organization audit 2026-10-02.md>) is the organization audit of the repo with the changes applied; [2026-10-05](<Reviews/Sync and sharing bug hunt 2026-10-05.md>) is the sync and sharing bug hunt (findings only, nothing fixed yet). [2026-10-11](<Reviews/Bug hunt 2026-10-11.md>) is the hunt over the oldest code no earlier hunt had read (findings only, nothing fixed yet).

### Manuals (these stay in `Documentation/`)

Project documentation lives outside the synchronized Xcode source folders so it is not compiled or copied into the app bundle. Two Python scripts read the manuals beside them, so `Documentation/` keeps only these two folders.

- [Manuals](<../Documentation/Manuals/>): `DeveloperManual.md`, `UserManual.md` and the two PDF generator scripts (`generate_pdf.py`, `generate_user_pdf.py`).
- [Generated](<../Documentation/Generated/>): the generated PDF manuals.

Regenerate the manuals from the repository root. Each script reads its Markdown source from `Manuals/` and writes the PDF to `Generated/`.

```bash
python3 Documentation/Manuals/generate_pdf.py
python3 Documentation/Manuals/generate_user_pdf.py
```

Check the repository structure after moving files or changing folders. It checks that the completed organization remains intact without compiling the app.

```bash
Scripts/check_repository_structure.sh
```
<!-- other-documents:end -->
