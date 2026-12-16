# MCP Server (Claude Desktop Integration)

The app embeds a Model Context Protocol server on macOS so MCP clients —
primarily Claude Desktop — can read the notebook and record observations
through the running app. The app stays the sole owner of the Core Data +
CloudKit stores; nothing touches the SQLite files from outside.

## Architecture

```
Claude Desktop ──stdio──▶ Scripts/mcp/cosmic-daybook-mcp (nc relay)
                                   │ AUTH <token> preamble, then MCP bytes
                                   ▼
                            127.0.0.1:43117
                                   │
                     MCPSocketServer (NWListener, actor)
                                   │ newline-delimited JSON-RPC 2.0
                     MCPRequestHandler (protocol dispatch)
                                   │ @MainActor tool handlers
                     MCPNotebookTools ──▶ shared CoreDataStack.viewContext
```

- **Transport.** MCP stdio framing (newline-delimited UTF-8 JSON-RPC 2.0,
  spec revision 2025-06-18) carried over loopback TCP. The bridge script
  sends one `AUTH <token>` line, then relays lines verbatim through a small
  Perl relay (macOS's `/usr/bin/perl`, core modules only), so the whole
  protocol lives in the app.
- **The bridge outlives the app** (2026-10-29). Claude Desktop starts a
  bridge once and never restarts it, and the old `nc` relay exited with the
  app: after any quit or restart of the app, Claude still listed the tools
  but every call failed with no message until Claude itself was quit. Now a
  request the app was still answering when it went gets a plain error
  ("closed before it answered … check whether it was saved"), never a
  resend, since the app may have saved a change first; the next request
  runs the bridge's checks again (`COSMIC_DAYBOOK_BRIDGE_CHECK=1`, which
  may launch the app as below) and connects on a fresh `AUTH` line. The
  server keeps no per-connection state, so no new `initialize` is needed.
  The bridge writes each drop and reconnect to stderr, which Claude Desktop
  keeps in `~/Library/Logs/Claude/mcp-server-cosmic-daybook.log` (times in UTC).
- **Why TCP, not a Unix socket.** Tried and rejected empirically: the App
  Sandbox only permits *binding* Unix sockets inside the app's own (group)
  container — a `temporary-exception.files...read-write` entitlement grants
  file I/O but not the sandbox's `network-bind` operation, so binding in
  `~/.cosmic-daybook/` fails with EPERM. And every path the app *can* bind
  (container, group container) is TCC-gated by macOS container protection
  for external processes, which would break or prompt every MCP client.
  Loopback TCP via `ENABLE_INCOMING_NETWORK_CONNECTIONS = YES` is the
  sanctioned route; the listener binds strictly to `127.0.0.1` (port
  43117, mirrored in the bridge script) and is never reachable from the
  network.
- **Auth token.** Because any local process may connect to loopback, the
  server requires a preamble line `AUTH <token>` before any MCP traffic;
  otherwise it drops the connection. The per-install random token lives at
  `~/.cosmic-daybook/mcp.token` (`0600` in a `0700` dir) — written by the
  app via a scoped home-relative entitlement exception (the app resolves
  the real home via `getpwuid`, since `NSHomeDirectory()` is the container
  under sandboxing) and read by the bridge script.
- **Protocol layer** (`Services/MCPServer/`): `JSONValue` (Codable/Sendable
  JSON), `JSONRPCMessage` (requests, ids, responses, error codes),
  `MCPRequestHandler` (initialize/version negotiation, ping, tools/list,
  tools/call; notifications are consumed silently; tool failures return
  `isError: true` results, protocol failures return JSON-RPC errors).
  Platform-neutral and covered by unit tests.
- **Annotations.** Every `MCPToolDefinition` declares an
  `MCPToolAnnotations` value — the spec's `readOnlyHint`, `destructiveHint`,
  `idempotentHint`, `openWorldHint` — and `tools/list` emits it as the
  descriptor's `annotations` object, so a client can tell a read from a
  write before prompting and the model knows which calls are safe to make
  freely. Five presets: `.readOnly` (the 20 reads), `.write` (creates — a
  second call may create again; `change_schedule_day`), `.idempotentWrite` (edits in place —
  `update_*`, `mark_*`, `reschedule_presentation`, `resolve_follow_up`,
  `day_pad`), and `.destructive` (`set_timetable`, `discard_presentation`,
  `remove_student_from_work`, `skip_year_plan_entries`, `clear_year_plan`,
  `remove_lesson_attachment`),
  and `.outwardSend` (`send_attendance_to_school`, below).
  The field has no default, so a new tool cannot forget it, and
  `MCPToolRegistryTests.annotationsClassifyEveryTool` pins the exact
  non-read-only and destructive sets as literals — a misclassified tool is a
  red test, not a silent change to what a client prompts for. `openWorldHint`
  is false everywhere but one: every other tool reads and writes only the
  local notebook. **The exception (2026-10-12) is `send_attendance_to_school`**
  (`.outwardSend`), the first tool whose effect leaves the Mac: it sends the
  day's attendance to the school's ParentLocker site, so a client should
  treat it as acting on the outside world and prompt for it. It is not
  idempotent (each send records the day's send again), and not destructive
  (ParentLocker keeps every mark it had; only marks that differ change).
  `MCPToolRegistryTests` pins the open-world set to exactly that tool.
- **Write journal.** A record filed over MCP is otherwise indistinguishable
  from one the guide typed, and the note entity's `reportedBy` /
  `reporterName` cannot carry the distinction — they mean guide-versus-
  assistant in the classroom and the speaker label in exports. So
  provenance is a device-local, append-only journal instead:
  `MCPRequestHandler` takes an `onWrite` closure, and after every successful
  call of a tool whose `readOnlyHint` is false (errors and reads never
  qualify) it hands over an `MCPWriteRecord` — timestamp, tool, the
  arguments re-encoded compactly, the first 300 characters of the receipt,
  the citations scanned out of it, and the destructive flag.
  `MCPServerService` wires the `MCPWriteJournal` actor, which appends one
  JSON line to `<Application Support>/MCP/writes.jsonl` and keeps the newest
  half when the file passes 2 MB; a write failure is logged, never thrown
  into the tool call. `notebook_status` with `view: "recent_writes"` reads it back. Nothing in the
  journal leaves the Mac and nothing in it is needed by the app.
- **Catalogue cost.** The whole catalogue is sent on every connection —
  about 68 KB, roughly 17k tokens, when it held 82 tools; it holds 64 since 2026-11-04 and has not been re-measured — and schemas are two thirds
  of it. Batch tools therefore describe their fields once at the top level
  and strip descriptions from the array-item copy
  (`JSONValue.withoutDescriptions`); descriptions carry what the model needs
  to call the tool correctly (dedup, refusals, confirm rules) and not the
  "as the in-app control would" reassurance, which lives in this document.
- **Socket layer**: `MCPSocketServer` (macOS-only actor) owns the
  `NWListener`, accepts any number of concurrent clients, buffers lines
  per connection, and answers sequentially per connection.
- **Lifecycle**: `MCPServerService.shared` (macOS-only, `@Observable`)
  starts/stops the socket server when the app-wide services start
  (`AppServicesLauncher`, once per process — see
  `CosmicDaybookApp+Startup.swift`) and from the Settings toggle
  (Settings → AI Features → Claude Desktop, backed by
  `UserDefaultsKeys.aiMCPServerEnabled`, default **off**).
- **MCP-only launch** (2026-09-25): when the bridge has to launch the app it
  passes `-CosmicDaybookMCPAutolaunch YES` (read from argv by
  `AppLaunchMode`; launch arguments are never persisted), and that launch is
  a server only. The main `WindowGroup` gets
  `.defaultLaunchBehavior(.suppressed)` — every other launch keeps
  `.automatic`, SwiftUI's default — so no main window or `RootView` is
  built, and `AutoBackupAppDelegate.applicationDidFinishLaunching` starts the
  app services through `AppServicesLauncher` instead (store bootstrap, sync,
  backups, Spotlight, this server). `MCPIdleQuitController` quits with
  `NSApp.terminate` — an ordinary quit, so the quit backup runs — once no
  client has been connected and no window open for ten minutes
  (`MCPIdleQuitPolicy`, pure and unit-tested). Clients are counted in
  `MCPSocketServer` once past the `AUTH` line (a bridge's `nc -z` probe does
  not count) and surface as `MCPServerService.connectedClientCount`; windows
  are counted by AppKit's reopen rule (visible `NSWindow`s, not panels,
  minimized ones included). The port closes just before the quit (awaited,
  so it is shut before terminate begins), so a session that starts during
  the quit backup gets a fresh copy from its bridge. The quit itself starts
  from a run-loop timer (`MainRunLoop.performOutsideMainQueue`), never from
  the countdown task, and the quit backup's 25-second limit is a run-loop
  timer too (`QuitReplyGate`): AppKit waits for a `.terminateLater` reply in
  a nested run loop, and when that loop sits inside a main-actor task the
  main queue never drains, so no other main-actor task (the backup, a
  task-based timeout, the server's stop, every tool call) can run. That is
  how an idle copy froze mid-quit on 2026-10-18, still accepting
  connections it never answered. A Dock click with no window open opens the main window: SwiftUI
  also consults the suppressed launch behavior there, so the delegate's
  `applicationShouldHandleReopen` does it through `MainWindowOpener`: with
  an `openWindow` captured from the menu bar's commands
  (`MainWindowOpenerCommands`) when SwiftUI has evaluated them, else by
  performing SwiftUI's own File ▸ New Window menu item (found by its title,
  else the first File item with an action and a target of its own; not by
  ⌘N, which the app's New Lesson… shares). On macOS 27.2 the menu bar is built without
  that commands body ever running while no window is open, so the captured
  action was never there and a Dock click opened nothing (2026-11-03); the
  menu item path is what opens it now. On a normal launch `responds(to:)`
  hides the delegate method. Closing the window again restarts the
  countdown.
- **Which copy it launches** (2026-09-26): `/Applications/Cosmic Daybook.app`
  by path when it exists — a Release build of `main` that
  `Scripts/install_release.sh` puts there — and otherwise `open -b` with the
  bundle id. Every Xcode build registers another copy under the same bundle
  id, worktree builds of unmerged code among them, and `open -b` may pick any
  of them. If the installed copy is there but will not start, the bridge
  reports "not listening" rather than trying another copy. The installed copy
  has only what `main` had when it was installed, so rerun the script after
  merging. To try unmerged code against the notebook, quit the installed copy
  and run that build (from Xcode, or `open` on its path): the bridge relays
  to whichever copy is listening and launches nothing while one runs.

## Tools

The server lists **71 tools** (56, plus the Up next trial's `up_next`, `set_target` and `mark_ready` from 2026-11-28 and 30, `set_strand` from 2026-12-04, and the library clean-up's `library_census`, `compare_census`, `merge_lessons`, `undo_merge` and `rehearse_merge` from 2026-12-04; then, with the Jewish school add-on's `parsha_week` in and Restock's three tools out, the Up next running list's `set_day_times`, `arrange_up_next` and `notes_for_claude` (2026-12-10), `present_again` and `keep_together`, `up_next_exceptions` (2026-12-13) and `up_next_settings` (2026-12-14), then `update_meeting_entry` (2026-12-16)) (`MCPToolRegistryTests` pins the list, one line per
tool). Round-two Simplify, Phase 6 (2026-11-04) took it from 97 to 64: tools that
answered questions about one subject became one tool. The cuts of 2026-11-21 and 22 (plan "Cut unused features and close the lesson loop") took eight more, to 56.

- **`student_record`** is everything about one child: `student_name` once and
  `sections` — `profile`, `up_next`, `attendance`, `curriculum_map`, `meetings`,
  `observations`, `presentation_history`, `tracks`, `work` — each the body of the
  tool it replaced (`profile` and `up_next` added 2026-12-04, `up_next` from the
  same rule as the roster's Up next column, `StudentUpNext`). With `sections` left
  out (2026-12-04) it returns the essentials: profile, presentation_history,
  up_next, work, observations, attendance. One section comes back bare; several come back each under `## <section>`.
  `days_back`, `limit`, `since`/`until`, `granularity`, `lesson`,
  `include_completed` and `include_inactive` apply to the sections that read
  them (their ranges and defaults are in the schema).
- **Tools with a `view`** (`MCPCombinedTools.swift`, `MCPNotebookTools+CombinedReads.swift`):
  `list_students` (`roster`, `snapshot`), `notebook_status` (`sync`, `recent_writes`),
  `albums` (`search`, `page`, `marks`), `class_progress` (`pending`, `ready`,
  `mastery_candidates`, `missing_observations`, `by_strand`), `list_todos` (`todos`,
  `open_follow_ups`), `families` (`guardians`) and
  `schedule_for_range` (`plan`, `unrecorded`, `meetings`). Every view is read-only and is the old
  tool unchanged: the other arguments go to that view's own handler, and a
  property two views read keeps each view's wording in its schema. A tool with a
  default view answers a call without `view`; the others refuse it, naming the views.
- **Restock (taken out 2026-12-10)**: `list_supplies`, `adjust_supply` and `mark_supplies` answer that it was taken out; formerly its needs were `list_supplies` with `stage` and `mark_supplies` with
  `new_needs` / `needs`; **a whole area of the curriculum** is `find_lessons` with `area`.
- **Retired with their features**: Going Out, Procedures, Book Club, the story shelf,
  Projects (all of it, including `list_projects`), Classroom Jobs, practice sessions and
  Apple Reminders, and, from the 2026-11-21 and 22 cuts, Parent Reports
  (`draft_parent_report`, `record_parent_communication`, the `families` view
  `communications`), recall checks (`class_progress`'s `recall` view), Community topics
  (`community_topics`, `update_community_topic`), Issues (`list_issues`, `update_issue`)
  and the Resources library (`list_resources`) — eight tools in all. Each feature's
  records stay in the notebook and in backups; nothing reads them over MCP (old recall
  checks still show in `student_record` and `class_curriculum_map`). Adding a tool back
  is a half-hour job; the git tag `retired/2026-11-cuts` holds the last build with them.

A retired name still answers (see **Retired** below).

Read tools share one set of conventions — entities are cited `[kind id=<uuid>]`, dates
are ISO 8601, student names resolve diacritic-insensitively with explicit
ambiguity errors. Days, times and weekdays are on the classroom's clock
(`AppCalendar.shared`, the zone set in Settings), both read from arguments
(`dayArgument`, `time`) and printed (`dayString`, `timeString`, `weekdayName`),
so a Mac set to another zone reads and answers what the class sees; until a
zone is set it is the device's own (domain logic review A4, 2026-11-27):

| Tool | Backing path |
|---|---|
| **Roster & search** | |
| `list_students` view `roster`, the default | `DataQueryService.fetchAllStudents`; each birthday carries the Hebrew birthday in brackets ("born 2015-03-04 (13 Adar 5775), age 11"), worked out by `HebrewBirthday` with the child's born-after-sunset flag |
| `search_notebook` | `SearchIndexService.shared.search`; a work result's snippet is its status in words ("Keep Practicing"), never the raw value |
| `list_students` view `snapshot` (was `classroom_snapshot`) | `MCPNotebookTools.classroomSnapshotText` (moved from Ask AI's `ChatContextAssembler` on 2026-10-18; pinned by `MCPClassroomSnapshotTests`) |
| **Lessons & albums** | |
| `find_lessons` | `CDLesson` fetch ranked exact name > partial name > area/sequence; a lesson holding files of its own ends with ` · files: '<title>', …` (up to three, then `+N more`; `LessonFileTitles`, one attachment fetch per call, lesson-scope files only, so a sequence-wide file doesn't mark every lesson in the sequence); since 2026-12-04 a lesson with prerequisites also ends ` · needs: <names>` (`LessonPrerequisiteNames`: `prerequisiteLessonIDs` by name, in stored order, ids that match no lesson skipped), in the query results and the area listing alike |
| `find_lessons` with `area` / `sub_area` (was `list_lessons_by_area`) | one area or sub-area in taught order, no cap — `orderInSequence` then name within a sub-area, sub-areas in the scope map's saved order (`LessonsViewModel.groups`); within a sub-area the lessons sit under `Section: <name>` headings in the map's band order (`LessonSectionGrouping.bands`), the unsectioned ones under `No section` — the only read that shows a lesson's `section`; the same ` · files: …` suffix as `find_lessons`, from one attachment fetch for the whole listing |
| `create_lesson` (write) | `LessonRepository.createLesson` + the sub-area renumbered and the area's `sortIndex` rebuilt the way `LessonsRootViewReordering` does after a drag; idempotent on name within a sub-area, creates a sub-area but never an area; the sub-area label "Ungrouped" that `list_lessons_by_area` prints means no sub-area, and unfiled lessons keep their place in the area's order |
| `update_lesson` (write) | the lesson detail's Save path (fields set in place, one save); a sub-area move mirrors `moveLessonToSequence` — end of the target, both areas' `sortIndex` rebuilt; a move into a sub-area that already has a lesson of that name is refused, as Add Lesson refuses it (`LessonRepository.refuseDuplicateName`, the lesson editor's check: a rename that keeps the lesson's own name key, such as a change of capitals in a pair filed before the check, still saves), and the sub-area label "Ungrouped" means no sub-area. `prerequisites` (2026-11-21, ids or exact names) replaces the lesson's list (`prerequisiteLessonUUIDs`), as the lesson editor's Prerequisites does, and an empty list clears it; a lesson named as its own prerequisite refuses the call. Until a child has had them, the Checklist and the ready queue (Groups, Today, `class_progress` view `ready`) hold her at "Ready, check first" with the reason "<lesson> not yet presented". It is a reason to look, never a lock. `album_id` + `album_page` (2026-12-04, plan "Library essentials", Step 4; the only way to set a link since the album matcher was retired) link the lesson to an album page through `LessonAlbumLinks`, the lesson page's writer: the album by its filename as a citation gives it (or its title), the page one-based; the outline title is stored only when an entry starts on that page, so `reresolvePages` never moves a page inside an entry. The album is found before the write scope opens (`libraryAlbums` loads the library, without waiting for the search indexes); half a pair, an album this Mac doesn't have, or a page past the end refuses and writes nothing. An empty `album_id` removes the link. Tests: `MCPCurriculumToolsAlbumLinkTests`, `LessonAlbumLinksTests` |
| `reorder_lessons` (write) | `moveLessonsInArea`'s write — `orderInSequence` renumbered across the sub-area, `sortIndex` rebuilt across the area; unlisted lessons keep their relative order after the listed ones. With `sub_areas` instead (2026-11-09) it sets the area's sub-area order through `SubAreaOrder.save`, the Class Grid's Move Up / Move Down write: each strand's place (`CDStrand.orderIndex`, schema 26), saved, then the copy in iCloud key-value storage (`FilterOrderStore`) older builds read; a failed save refuses and writes neither |
| `attach_file_to_lesson` (write) | `LessonAttachmentService` — the Files card's writer — `validate` (the real content type must be a PDF or an image, at most 50 MB) then `add` (lesson scope, a copy in Lesson Files, `fileName` keeps the title as given) or, for a lesson file of the same title (`existingAttachment(titled:on:)`: the title as written, in any case and with or without accents, never the ASCII-only name on disk) or the file the optional `replace` names (its id, else its title; a name matching none of the lesson's files is refused, writing nothing), `replace` (same record and id, so its place in the list and its main-file star stay; a new copy under a new name, the old file to the Trash after the save; identical bytes and note reply "Already up to date" and aren't journaled). A `title` passed with `replace` renames the replaced file (`rename`), refused when another of the lesson's files has it. Since 2026-12-04 (plan "Library essentials", Step 1) a same title replaces by default; `replace_existing: false` refuses it, naming the file. The path is checked first by `MCPAttachFolders.Access.withReadAccess` (below). A file titled "… remade album pages" (`LessonPlanDocument.isRemadePages`) becomes the lesson's main file (`primaryAttachmentID`) when the lesson's star points at nothing it still reaches: in the same save as an add (`add(starringRemadePages:)`), or after a replace (`starAsPagesIfRemade`); a star the guide set is never moved. Receipts are built from the saved record and cite `[lesson id=…]` and `[lessonAttachment id=…]`, and say when the file is (still) the main file. Tests: `MCPLessonAttachmentToolsTests+MainFile` |
| `list_lesson_attachments` | `LessonFileStorage.getAttachments(includeInherited: true)` — the lesson's own files, then sequence- and area-wide ones from another lesson, each with title, scope, type, size, added, changed (`lastChanged`) and source note |
| `remove_lesson_attachment` (write, `.destructive`) | `LessonAttachmentService.remove`, the Files card's delete: the record goes (and the lesson's primary file when it was that), and the file goes to the Trash only when nothing else uses it. Two-step: without `confirm` it reports and writes nothing |
| `albums` view `search` (was `search_albums`) | `AlbumCorpusLookup.search` — teaching-album PDFs |
| `albums` view `page` (was `get_album_page`) | `AlbumCorpusLookup.page` — one album page's full text |
| **Observations & presentations** | |
| `student_record` section `observations` (was `student_observations`) | `CDNote` fetch + `NoteScope` filter — `days_back` (default 30) or an explicit `since` / `until` window (`DayWindow`, YYYY-MM-DD, inclusive days), `limit` 1–200 (default 40), newest first with a "showing N of M" trailer |
| `student_record` section `presentation_history` (was `student_presentation_history`) | presented `CDLessonAssignment`s, newest first — `limit` 1–200 (default 10), `since` (YYYY-MM-DD), and `lesson` (id or name) narrow it; with `lesson` the child's `CDLessonPresentation` record is read as well, so a checklist mark with no dated presentation is reported rather than read as "never had it". A lesson this child has had more than once carries its ordinal, and the reason if the record's notes open with one: `(2nd time; second pass)`, `(2nd time; review)`, or `(2nd time)`. The first giving of a lesson, and a lesson given once, say nothing |
| `class_progress` view `missing_observations` (was `presentations_missing_observations`) | `PresentationObservationCoverageService`, judged child by child: a group presentation is listed while any child on it has no observation about her, and the line names those children; takes the same `since` / `until` window |
| `create_observation` (write) | `CDNote` + `syncStudentLinks` + `safeSave`, mirroring `LogObservationIntent`; an optional `date` back-dates the note the way `create_meeting_entry` does. A `notes` array files several in one call — every name and date resolves before anything is written, one save covers them all. An identical note (same trimmed body, same student scope, same day) is reported and cited rather than filed again, unless `force` is true; the guard also catches a duplicate inside one batch. Tags take the notebook's stored spelling and color (`TagHelper.canonicalTags`, 2026-11-21): "social" files under "Social\|Purple", a name the notebook doesn't have yet is filed Gray, and a tag that names its color keeps it |
| `update_observation` (write) | `NoteRepository.updateNote` + `safeSave` — body, tags, follow-up and report flags, and the children the note is about, by note id. `student_names` replaces the note's scope rather than adding to it and re-syncs the link rows. An empty list reads as the note editor reads an empty pick (`NoteScope.forSelection`): the whole class, or, for a note on a presentation, the children who had it (2026-11-21; it used to widen a presentation's note to the whole class). Tags take the stored spelling and color, as `create_observation`'s do. The presentation relationship is left alone, matching the in-app editor, which attaches a note to its context only at creation. A quick note carries the tag `to fill in` (`QuickNote.tagName`); replacing the note's body (`text`) drops that tag, because the words are now the full observation (`QuickNote.removingTag(from:)`). Changing only tags or other fields leaves it |
| `record_presentation` (write) | `LifecycleService.recordPresentation` + `PresentationOutcomePersistenceService.persistObservations` + `CaptureFollowUpPersistence.persist` + `safeSave`, mirroring the command bar's `saveCaptureProposal`. The record is the one `PresentationRecorder.resolvePlan` picks, the same answer the command bar and Siri get (2026-11-21): a presentation of the lesson already given that day to these children is edited, not duplicated (it keeps its time and its children's follow-ups); then a plan waiting for exactly these children; then a plan that holds them and others, which they are split off (the others keep the plan, its day and its notes); then a new record. Notes filed for an earlier day carry that day from the start. Each `student_observations` item may carry the guide's decision as `follow_up` (the Given sheet's words `had_it`, `practising`, `follow_up`, `mastered`, `not_ready`, `absent`, and the older `practice`, `follow_up_work`, `re_present`, `ready_for_next_lesson`, `continue_observing`) plus `follow_up_detail`; `follow_up_text` (per filing, 2026-12-06) is the Given sheet's one "What to do" line, titling every `follow_up` child's work unless her own `follow_up_detail` names it; a `presentations` array files a whole day — every item resolves first, then one save. Every filing's origin is settled before anything is written, and a filing that would put a lesson on a child's record a second time is refused unless it carries `purpose` (`second_pass` / `review`) — one refusal names every such filing in the call, and nothing is written. Re-filing the same lesson/children/day (an edit) and completing a plan (which passed the guard when it was made) are exempt. A batch resolves one filing at a time: a plan or record claimed by an earlier filing in the call isn't used twice, the same lesson, children and day filed twice updates the first, and a second giving on another day needs `purpose`. A batch is filed in date order, so the guard and the plan a giving claims don't depend on the order the caller listed them in; the receipts keep the caller's order. **`planned_presentation_id`** (per filing, `MCPNotebookTools+PlannedFiling.swift`; 2026-11-21) completes that exact plan even when the group differs: the `lesson` may then be left out; the record takes the plan over and adds any extra children; a child on the plan who wasn't there stays planned on it (the existing split); one plan can't be named twice in one call; a plan already given is refused. A child still practicing an earlier lesson in the sequence gets a warning line (below). Practice and follow-up work gets no due date and no check-in (since plan "Lessons essentials", step 8, 2026-12-04; it used to get one on the day `PracticeCheckInTiming` picks), and each recorded child's row carries her outcome (`outcome`: `hadIt`, `practising` for `practice`, or `followUp` for `follow_up`/`follow_up_work` since 2026-12-06; schema 27, no model change). Filed again, a follow-up row keeps the review day it has. Work made with no title is named "Practice: <lesson>" or "Follow up: <lesson>" (`WorkRepository.createWork`); reads print the lesson name when a title is empty |
| `mark_mastered` (write) | `MasteryMarking.mark`, the one mastery write the Checklist, the presentation sheet's pill and the work page's offer use too (2026-11-21) — every `CDLessonPresentation` row the child has for the lesson becomes a mastery mark in place, with `masteredAt` set (today, or an explicit `date`). Her open work on the lesson closes as Mastered (`WorkLogService.log`); on a row she shares with classmates only her part is finished (`WorkLogService.finishPart`), and that row closes as Finished once hers was the last part open. The reply says, child by child, what happened to her work: closed as Mastered, her part of shared work finished while classmates keep it open, or the shared work closed as Finished. Refuses the whole call, writing nothing, if any named child has no presentation of the lesson on record — it never manufactures a row. A child already mastered (any row a mastery mark, `SequenceStanding.isMasteryMark`) keeps her original date, and her other rows take that date. `unmark: true` takes the mark back instead (`MasteryMarking.unmark`): only her mastery rows change, back to presented with no mastered date; her presentations and her work, closed or not, stay as they are, and a child who wasn't mastered is named as having nothing to take back. A `marks` array confirms several lessons at once: every item's lesson and every child resolve before the first row is touched, so one unrecorded name refuses the batch (`marks[i]: …`), and one save covers them all; the single form and `marks` together are refused |
| `class_progress` view `mastery_candidates` (was `mastery_candidates`) | the read that feeds that batch, and the only thing standing between "presented" and "mastered" that does not require a second trip through the record. `PresentationRecordIndex` gives every enrolled child's given-but-unmarked lessons; a pair is a candidate only with evidence beside the presentation — confirmed ready at capture (3, cited with the day), a closed `.practiceLesson` `CDWorkModel` (3 when its status is `mastered`, else 2), a `CDLessonRecallCheck` with the retained outcome (1) — ranked by summed weight, ties to the lesson given longest ago. `student`, `area`, `group_by` (`student` / `lesson`), `limit` 1–200 (default 40) narrow it. It never writes: it closes with the exact `{"marks":[…]}` JSON for `mark_mastered`, to be sent only once the guide says they assessed those children. Only practice that came back Mastered (3) or legacy Done (2) counts; Keep Practicing and Incomplete don't |
| `update_student` (write) | `StudentRepository.updateStudent` + `safeSave` — nickname, names, birthday, level, `born_after_sunset` (true moves the Hebrew birthday to the next day's date; stamps `modifiedAt` like the rest); accepts a name or a student id. A level change is a dated step in her level history (`StudentLevelHistory`, a `CDLevelChange`; one undone the same day leaves none). Since 2026-11-21 it also takes `enrollment` (`enrolled`, `withdrawn` or `transferred`) and `last_day` (YYYY-MM-DD, her last day in class, inclusive; today when she leaves without one), written together through `StudentRepository.updateEnrollment`, the student page's write. `last_day` alone moves a departed child's last day and is refused for an enrolled child. Leaving always runs the departure cascade (`StudentDeparture.carryOut`), which the student page only offers: she comes off unpresented plans and still-planned year-plan entries after her last day (all of them, undated and overdue too, once that day has passed), out of the schedule's groups from the day after it (`TimetableService.takeOutOfGroups`), and, once her last day has passed, her open work that is hers alone closes as Incomplete; work she shares stays open for the others. The reply says what the cascade changed. Coming back clears the last day and puts back to planned only the year-plan entries her departure skipped (`StudentDeparture.returning`). Since 2026-12-06 it also takes `meeting_rhythm` (`default`, `1_week`…`4_weeks`, `off`), the Edit form's Meetings picker (`MeetingRhythmChoice`, schema 28 `Student.meetingRhythmDays`) |
| **Schedule** | |
| `schedule_for_range` view `plan`, the default | `TodayDataFetcher.fetchLessons` / `fetchCalendarEvents` + `CDWorkCheckIn` (resolved through `resolvedWork`, the relationship or the `workID` string) + the day's pad (`TodayDataFetcher.padText`: two devices' copies read as one, without joining, since this tool only reads; the old `CDCalendarNote` rows are copied into the pads by `CalendarNotePadCopy` on the Mac; one not copied yet (not marked copied on its row, `CalendarNotePadCopy.copiedMark`, and its text not in the pad) is listed after the pad as an older note, read-only, from one fetch for the span's months) + `SchoolCalendarService.isNonSchoolDaySync`; capped at 60 days. A check-in whose work is gone is labelled an orphan, never printed as an unassigned plan. A presentation's `scheduledFor` is read through `DayHalfPlanner.moment` and printed as "in the morning" / "in the afternoon" unless a time was actually set — a base hour on the minute is an ordering slot (the rank lives in seconds 0–58) and midnight is a pre-79ff3714 row, so printing either as a clock invented a 09:00 nobody had chosen; a set time of exactly 9:00 or 2:00 is stored at second 59 and prints as that time (plan "Lesson times on cards", decision 4). A day's presentations are listed in the shared order (`LessonAssignmentOrdering`): morning then afternoon, set times first by clock, then the hand order. A student filter shows only the work that is hers by the one ownership rule (`WorkOwnership`, 2026-11-21): her own copy of linked work, and a row she shares when she has no copy of her own, and an unfiltered linked copy reads "Maya's copy (with …)" |
| `schedule_presentation` (write) | `PresentationFactory.makeDraft` + `schedule(onDay:keepingTimeUsing:)` — or `schedule(for:)` at `DayHalfPlanner.settingTime` when an `HH:MM` `time` is given, the same write the card's time picker makes, so `09:00` and `14:00` stick — reusing an existing unpresented plan for the same lesson and exact student set rather than duplicating it. Without `time` a new plan takes its place in the day's morning half (`UIConstants.morningHour` as the ordering base), and the receipt says "in the morning" rather than naming a time nobody set; a reused plan with a set time keeps it on its new day. `time: "none"` puts the plan in the morning half with no time. Refuses days `SchoolCalendarService` says school is out, in `schedule_meeting`'s words. Refuses, too, when `PresentationRecordIndex` says a named child already has the lesson on record (any day before the one asked for, or an undated mark) — naming each child and her days — unless `purpose` says which repeat this is: `second_pass` also sets `needsAnotherPresentation` on her most recent presented assignment, and either purpose opens the plan's `notes` with `Second pass — planned YYYY-MM-DD` / `Review — planned YYYY-MM-DD`. Refuses before any of that when a named child is withdrawn or transferred, naming her and her departure day. The reply ends with any of the plan's children who are with another teacher that day (`MCPNotebookTools.awaySuffix`: `AwayTimes.days` for the one day, worded by `AwayText.scheduledLines`): "Lucy T is with Morah Devora 9:50–10:20." when a set time overlaps the group (a lesson is taken as `LessonLength.assumedMinutes`, 30, long; a group ending as the lesson starts doesn't count), "Lucy T is away 9:50–10:20 that morning." for a plan with no time and a group in its half. Since 2026-11-21 the day's busy picture also counts children leaving early or absent, the guide's own turns ("During your turn in Adolescent room (10:45–11:30)." for a set time that overlaps one; a lesson for adolescents only belongs in his turn in the adolescent room) and Out Today ("You're out that day."). It never refuses for that. **Two in one half** (2026-12-13, `twoInHalfSuffix`, plan "Two lessons in one half of the day"): the reply also ends with "Simma Z has two lessons this morning: The Concept of a Multiple at 9:45 and Subtraction at 10:45." for each of the plan's children who then has two or more of the guide's planned lessons in its half (noon splits the day, `ScheduleDayHalf`), from the same rule the Schedules warnings use (`ScheduleDayResolver.twoInHalfWarnings`); a child an Up next exception lets have two that half (`ScheduleDoubleUps`) isn't named. A warning, never a refusal. Each child's matching planned year-plan entry is promoted into the plan and moves to its day (`YearPlanPromotionService.promoteMatchingEntries(into:scheduledFor:)`). **Warning lines** (2026-11-21, `MCPNotebookTools+PracticeWarnings.swift`): one line per named child who still has practice open on an earlier lesson in the same sequence, such as "Ora L still has practice open on The Distributive Law (since Nov 2)." (read through `WorkToShowFirst`, the same answer as the app's "Before you start"). It is a warning, never a refusal. Planning a later lesson also moves the earliest open check-in on that child's earlier work in the sequence to the school day before it (when none falls by then) (`PracticeCheckInTiming.followPlannedLessons`); done check-ins are untouched |
| `reschedule_presentation` (write) | the assignment's own `schedule(onDay:keepingTimeUsing:)` / `schedule(for:)` / `removeTime()` / `unschedule()`; takes the same optional `time`, and `time` alone re-times the day the plan already has. A new `date` without `time` keeps a set time (a time stays with the lesson until it is changed or removed); `time: "none"` takes it off — the lesson stays in the half the time was in (a plan with no time keeps its half), at the end of the hand order, on its own day or on a new `date`. Year-plan entries promoted into it move to the new day as a day only, never a clock time. Its reply ends with the same away and two-in-one-half sentences as `schedule_presentation`'s (not after `unschedule`). Refuses presentations already given. A move to an earlier day also moves the children's open practice check-ins in that sequence earlier (`followPlannedLessons`); a move to a later day does not call it |
| `discard_presentation` (write) | the planning list's context-menu delete — `context.delete` + save, notes cascading — confirm-gated like `remove_student_from_work`: no `confirm` = report only (lesson, day, roster, note count), `confirm: true` = deleted in that call, whether or not a report was asked for first; a year-plan entry promoted into the plan goes back to `planned`; refuses presentations already given |
| `update_presentation_roster` (write) | the detail view's Save shape — `studentIDs` rewritten in place, `modifiedAt` stamped, confirmed ids pruned; refuses an empty group and presentations already given, and refuses `add_students` naming a withdrawn or transferred child — `remove_students` still takes her off, which is how a departure is cleaned up; adding a child who already has the lesson is refused unless `purpose` is given, which is recorded per child as `schedule_presentation` records it; a child added has her matching planned year-plan entry promoted into the plan, on the plan's day, as the Checklist's toggle does (2026-11-21). Adding children prints the same practice warning lines as `schedule_presentation`, and the added children's open practice check-ins move earlier to the school day before the plan |
| **Work** | |
| `student_record` section `work` (was `student_work`) | the student's work by the one ownership rule (`WorkOwnership.work`, 2026-11-21): rows she owns, and rows she is on with no copy of her own. Each open row prints its due date (only a due date the guide set) and its next check, the earliest scheduled check-in (`WorkCheckInService.nextCheckDay`), and open work is sorted by whichever of the two comes first |
| `work_detail` | one work item: steps, check-ins, participants, linked notes; `Due:` is the guide's due date and `Next check:` the earliest scheduled check-in, since the due date no longer doubles as the check day (2026-11-21) |
| `assign_work` (write) | `WorkAssignmentService.create`, the one way work is given, which Quick New Work uses too (2026-11-21): one row per child, every copy of a group's work sharing one `assignmentID`, none of them a shared row, each copy naming the others once. Without `kind` the row is Practice once the lesson has been given to the child, Follow-Up before that (a plan alone doesn't count). `due_date` sets only the due date; `check_in_date` makes the first check-in through `WorkCheckInService.addCheckIn`, and a day school is closed moves to the next school day, which the reply says. Refuses, by name, a child who has already left (her last day is past); a child whose last day is still ahead can be given work, as in the app |
| `update_work` (write) | `WorkLogService.log`, the one write behind every status change in the app: `status` is the single vocabulary (`active`, `review`, `mastered`, `keepPracticing`, `incomplete`, `complete` = Done); a closing status stamps the completion, writes the `CDWorkCompletionRecord`, marks the day's check-in completed and skips later ones, so the pill leaves the Scheduled strip; `students` restricts the change to those children's linked copies (default every copy whose child is still in the class, plus the row itself; a copy belonging to a child who has left is her record and stays as she left it, `WorkLogTargets.resolve`, 2026-11-21) and a shared project row refuses a subset; the old `outcome` argument is accepted and folded onto `status`. Also `WorkLogService.finishPart` for `completed_by`; due date (`due_date` sets only the due date, never a check day), check-in completion, and check-in moves (`move_check_in_from` / `move_check_in_to`, required together — a closed day lands on the next open one like `update_year_plan_entry`; linked copies move together unless `move_check_in_for_this_child_only`, and a sibling whose check-in is already completed keeps its day and is named in the reply), and adding a check-in to existing work (`add_check_in_on` / `add_check_in_purpose`, made by `scheduleCheckIn` (`CDWorkCheckIn.make` on the day its guards landed on); a closed day moves forward the same way; every linked copy gets it unless `add_check_in_for_this_child_only`; a day that already has a scheduled or completed check-in gets no second one and the reply says so, a skipped one doesn't block; closed work is refused and a closed linked copy is skipped and named; the call's own `status` applies first, so reopening and adding in one call works). Since 2026-10-10: a move onto a day this row already has a check-in on is refused, and a linked copy with one there keeps its day and is named; a linked copy whose child has left gets no new check-in and keeps its day on a move, named in the reply; an add that changed nothing stays out of the write journal; linked copies are the rows that share the work's `assignmentID` (schema 25, 2026-11-21), whatever their titles, days or presentations have become. A row not filled yet falls back to `WorkGrouping`'s guess, which `WorkAssignmentFill` writes down at launch and after a restore: rows that name each other, for the same lesson and kind, created within 60 seconds (presentation and title don't matter once both rows have a creation date; when one minute holds two assignments of a lesson to the same children, each child is paired with her best-matching row). Undated rows keep the older rule (same presentation and title). `completed_by` naming a classmate on a linked copy is refused with their own copy's id (log that one with `status`); per-child completion is for genuinely shared rows: `completed_by` naming the owner of a linked copy, or the only child on the work, is refused toward `status` (log her status on her own row), and `completed_by` beside a closing `status` is refused (both record the finish, so the completion and note were written twice). `completed_by` stamps that child's part and writes her completion; the row stays open for the others, and when hers was the last part open the row closes as Finished through `WorkLogService.log`, so its check-ins and linked todos settle like any other close, and the reply says so (2026-11-21; a project finished child by child used to read Working for good). A child already recorded as finished is said to be, and nothing is written. `complete_check_in_on` is a "seen, unchanged" log, as Done on Today and on the work page is (`WorkLogService.log(checked:)`, 2026-11-21): every earlier check-in still waiting is settled with it, the work is stamped as seen, and its linked todos complete, which the reply names. The check-in keeps its own day unless that day is still to come; then it is dated today |
| `remove_student_from_work` (write) | `WorkDeletionService.removalPlan` / `apply`; refuses until called with `confirm: true`, and reports owner promotion, passenger drops and linked-copy deletion before doing any of it |
| **Attendance** | |
| `attendance_for_day` | `attendanceStatuses(for:on:)` — deduplicated per student/day; the day's send as "Front desk email: …", or with ParentLocker picked "ParentLocker: …" (or "not sent yet"), plus for today this Mac's ParentLocker line and the children it left alone. When marks changed after the day's latest send, it adds "2 changes since 9:02 AM · Send an update" ("· Update it in ParentLocker" after a ParentLocker send): the children whose record's `modifiedAt` is after it, one record per child (`AttendanceEmailLog.changesSinceReported`, 2026-11-21). Today's ParentLocker send is left out, since ParentLocker follows today's marks as they change. Worked out, never stored |
| `student_record` section `attendance` (was `student_attendance`) | `CDAttendanceRecord` + `deduplicatedPerStudentDay()`, with a tally |
| `send_attendance_to_school` (write, open-world) | `ParentLockerSync.send(day:preview:)`, the attendance screen's Send Now (plan "ParentLocker attendance"): the whole day's roll, through this Mac's own ParentLocker sign-in (the reply never carries it), changing only the marks that differ there and recording the day's send (`AttendanceEmailLog.recordSend(channel: .parentLocker)`). `preview: true` reads and plans only, whatever the method, and calls `markNothingWritten()`; so does a Debug build's send, which previews (`ParentLockerSavePolicy`). Refused in plain words with the email picked, signed out, or before the app's sync has started. Not wrapped in `undoingOnFailure`: it makes no notebook edit before it can refuse, and a send to ParentLocker can't be taken back |
| `mark_attendance` (write) | `CDAttendanceStore` — the permission + attribution + store-assignment chokepoint. One `student_name` + `status`, or a `students` array, or `mark_all_present` (everyone not named in `students` is marked present); every name resolves before any write, and `absence_reason` / `note` are refused alongside the batch forms because they are per-student. `mark_all_present` marks only the children with no mark yet (`CDAttendanceStore.markUnmarkedPresent`) and names anyone who kept an earlier mark; a top-level `student_name` + `status` joins the batch, and a lone top-level `status: present` with no child named is ignored (any other lone status is refused). A child named twice with one status is one mark; with two different statuses the call is refused, nothing written. Every named mark goes through `CDAttendanceStore.mark` (2026-11-20), so the call is refused, with nothing written, for a child not on that day's roll (not started, left), for anything but absent or unmarked on a day still to come (`mark_all_present` too), and on a day off unless `confirm_day_off: true`; `unmarked` clears every copy of the day, and `absent` on a child Close Arrival marked absent makes it the guide's |
| **School calendar** | |
| `school_calendar` | `SchoolYearStore` (start month/day, counter epoch — read from UserDefaults when no container is registered) + `CDNonSchoolDay` / `CDSchoolDayOverride` fetched over the window (default the current school year), read by day — a day marked twice (two devices) counts once and keeps a non-empty reason (2026-10-17); consecutive no-school weekdays with one reason collapse to a single line; `date` asks about one day through `SchoolCalendarService.isNonSchoolDaySync` |
| `set_school_days` (write) | `SchoolCalendarService.setSchoolDay`, the explicit form of the Settings grid's `toggleNonSchoolDay` — `date`, `dates`, or `from`/`to` (≤ a year; weekends skipped unless `include_weekends`), `in_session` false (default) or true, `reason` on no-school days; rows match the whole day, not only midnight (2026-10-17); a weekend has no `NonSchoolDay`, so a reason given for one is said not to be kept; a day already in the requested state is reported, not rewritten, and one save covers the call; making a day with attendance marks a day off says so, since its marks stop counting in the tallies (`SchoolCalendarService.markedDaysOffNotice`, 2026-11-21) |
| `update_school_calendar` (write) | `SchoolYearStore.startMonth` / `startDay` / `setCountersResetAtYearStart`, the Settings › School Calendar pickers; needs the `MCPAppServices` container; says when a moved start leaves the counter epoch behind |
| `up_next` | The Up next trial (plan "Up next lesson line"): `UpNextLoader` + `UpNextEngine`, the same read Today's Up next section draws: today's lessons by half, first in line next, the rest of the week (a preview), plans not recorded, subjects with no strand, questions, and the week grid. A card from a strand switched to Whole class for now is tagged "(whole class for now)". Never does the morning write. |
| `set_strand` (write, 2026-12-04) | One strand (`CDStrand`, schema 26; plan "Library essentials", Step 3), named by `area` + `strand`: `students` makes it their current Up next strand in its subject through `UpNextLedger.withPickRecords(in:).setStrands`, Today's strand picker's path (a History strand counts as Geography unless `counts_as` says Biology; an area Up next doesn't plan is refused); `whole_class_for_now` sets the Settings › Up next switch through `StrandService.setWholeClassForNow`; `rename_to` goes through `StrandService.rename`, which keeps the strand's id, so its place and every child's pick stay, and moves an older build's unlinked lessons too (a name the area already has is refused). One save; after it, the key-value order and picks older builds read are renamed too. A strand an older build's lessons have no record for yet is made first. |
| `set_target` (write) | Plan a lesson for the Up next trial: `UpNextTargetWriter`, the Plan a lesson sheet's path — an ordinary plan on a school day with year-plan promotion and practice check-in timing; a History lesson's counts-as (Geography unless `counts_as` says Biology) goes in the trial's iCloud key-value ledger. |
| `up_next_exceptions` (write) | Settings › Up next's special cases (`UpNextException`, plan "Up next in three layers", step 7), through the page's own ledger (`UpNextLedger+Exceptions`, `UpNextLedger+Assistant`). `list` (the default; writes nothing) gives each case's sentence, the lesson or work it waits for, its `[id=…]`, who added it and whether it is on, ended or overruled, then the assistant's suggestions waiting. `suggest` saves a records-only suggestion for the teacher's Add it; `add` saves a real case only at the permission "Add special cases" or with `teacher_confirmed` true (a matching suggestion then goes), else saves a suggestion and says so. The same case twice is never saved twice (equal apart from id and dates). `end` (or `off`), `on` and `remove`: `on` only for one that has ended; `on`, and `end`/`remove` of a case the teacher added, need that permission or `teacher_confirmed`; the assistant's own cases and suggestions it may end or remove freely. Arguments are checked in `+UpNextExceptionArguments`: one child for one-child kinds, `per_week` 1–10, `part` folded and an unknown one refused, an argument the kind or how long can't use refused with the right block named (never dropped, which would widen the case), dates not past, a `work_id` the child is on and hasn't finished, a `lesson_id` she hasn't had (or mastered). Runs inside `undoingOnFailure`; a failed save also puts the key-value copy back. |
| `up_next_settings` (write) | Settings › Up next's basics and More rules (`UpNextSettingsStore`). `read` (the default; writes nothing) says them in plain words with the assistant's permission. `propose` (only at "Also propose changes to More rules") keeps a records-only `UpNextRuleProposal` holding the one change (setting key and value, `UpNextRuleSetting`), never a whole set of settings, so the page's Look at it puts just that change into the draft; a value already standing is refused, Best size from is checked against the largest group, and the same proposal twice is kept once. `idea` keeps a wish the blocks can't say, counting repeats. It never applies a setting. |
| **Todos & follow-ups** | |
| `list_todos` view `open_follow_ups` (was `list_open_follow_ups`) | open `CDTodoItem`s + active `CDStudentFocusItem`s + `needsFollowUp` notes, optionally filtered to one student; `watching_only` narrows it to the app's Watching list (`WatchListFetcher` + `WatchListBuilder`, grouped per child, departed children left out unless one is named) |
| `list_todos` view `todos`, the default | `CDTodoItem` filtered by status, student, due window, someday, tag; the tag filter matches tag names ("Urgent", not the stored "Urgent|Red"), and each line prints its tags by name |
| `add_follow_up` (write) | `CDTodoItem` + `TodoTagHelper.syncStudentTags` + `safeSave`, mirroring `NewTodoForm.createTodo`; takes priority, scheduled date and the someday flag at creation, so a follow-up no longer needs a second `update_todo`. An identical open todo from today (same trimmed title, same students) is reported and cited rather than added, unless `force` is true; students may be named or given by id; `scheduled_date` with `is_someday: true` is refused, as `update_todo` refuses it |
| `update_todo` (write) | title, notes, dates, priority, someday, students (+ retagging via `TodoTagHelper`); setting a scheduled date takes the todo out of Someday, and moving it to Someday clears the date, as the app's When popover does; a When field that matches what the todo already has adds no change line, and a call that changed nothing says so and stays out of the write journal |
| `resolve_follow_up` (write) | completes a `CDTodoItem`, resolves a `CDStudentFocusItem` through `FocusItemService.resolve(_:)`, or clears a `CDNote`'s `needsFollowUp` flag through `NoteRepository.updateNote` — the three rows of the Watching list — by id; a repeating todo completes through `TodoCompletionService.complete`, which schedules the next occurrence |
| **Meetings** | |
| `create_meeting_entry` (write) | `CDStudentMeeting` + `FocusItemService` + `safeSave`, mirroring `MeetingDraftModel.complete` — reflection, lesson requests, guide notes, goals-as-focus-items; then `MeetingScheduler.completeBooking` deletes the student's booking for that day (or an earlier one still pending), as the Today agenda does when a started meeting is completed |
| `update_meeting_entry` (write) | Edits a saved `CDStudentMeeting` by `meeting_id` (2026-12-16): `date` (YYYY-MM-DD, refused for a day still to come, as `create_meeting_entry` does), `completed`, `reflection`, `focus`, `lesson_requests`, `guide_notes`. Only the fields given change; each replaces the old text and `""` clears it; a call with none is refused, and values the meeting already has reply "Nothing to change". Writes through `MeetingEdit`, the same value the app's Edit Meeting form (`MeetingEditForm`) saves, so a date on the meeting's own day keeps its time and texts are trimmed. Only the record changes: its booking, focus items and work reviews are untouched (`focus` is the written summary, not the goals) |
| `student_record` section `meetings` (was `student_meetings`) | `CDStudentMeeting` history with its work reviews and linked notes — the read side of `create_meeting_entry`; `limit` 1–100 (default 5) and a `since` / `until` window. Since 2026-12-06 it opens, as the `profile` section ends, with her meeting rhythm line (`meetingRhythmLine`, the `MeetingRhythm` rule the roster and Today read): her rhythm, her last held meeting with the school days since, and whether she is due |
| `schedule_for_range` view `unrecorded` (2026-11-21, `MCPNotebookTools+Unrecorded.swift`) | what is still open from the days just gone, for the 3:45 pm "End of the school day" chat: day by day, the lessons **planned and not given** (presentation ids, children, and each child's open-practice line), the **quick notes still tagged `to fill in`** (note ids), and days with an all-day "No School" calendar event that the school calendar still counts as in session (the app's school-day rule doesn't read calendar events, so it says which `set_school_days` call fixes the day). Closes with "To settle these:" and the calls for each item (`record_presentation` with `planned_presentation_id`, `reschedule_presentation`, `discard_presentation`, `update_observation`, `set_school_days`). Without `start_date` / `end_date` it covers the last 14 school days through today (`unrecordedSchoolDays`); at most 60 days are read. Read-only |
| `schedule_for_range` view `meetings` (was `scheduled_meetings`) | `CDScheduledMeeting`; uses `allStudentIDs`, so a group sitting lists its whole party; shows each booking's `purpose` and the work it is about |
| `schedule_meeting` (write) | `CDScheduledMeeting` via `MeetingScheduler.bookMeeting`, the meetings tab's date-picker path: one individual booking per student (another day moves it, the same day keeps it), group sittings untouched; refuses a day `SchoolCalendarService.isNonSchoolDaySync` says school is out; refuses a child who has left the class |
| **Families** | |
| `families` view `guardians`, the default (was `list_guardians`) | `CDGuardian`, optionally only those flagged `receivesReports`; without a named child, only guardians of enrolled children |
| `update_guardian` (write) | adds or edits a `CDGuardian` — name, email, relationship, report flag, notes. A parent of two children in the class has a row on each, and since 2026-11-21 the rows for one person share a `personID` (`GuardianPeople`, matched by email and name; guardians have no phone number). An edit changes every copy of that parent: name, email, relationship and the report flag reach the sibling's row too, and the reply says "Also changed on Leo's record." The notes stay on the one child's row |
| **Classroom operations** | |
| **Library & shelves** |
| `day_pad` (read + write) | `CDDayPad` for one day, the one day note (the Calendar's day note; Today's pad card was taken out on 2026-11-22, the record stays); writing replaces the day's text |
| `albums` view `marks` (was `album_marks`) | `CDAlbumBookmark` / `CDAlbumPageNote` / `CDAlbumHighlight`, cited as `[albumPage …]` so a mark can be followed with `get_album_page`. Pencil ink is excluded — it has no text |
| **Planning structures** | |
| `weekly_schedules` | the Schedules timetables (`CDTimetableLane` / `CDTimetableBlock` / `CDTimetableChange`; the old `CDSchedule` / `CDScheduleSlot` are no longer read): each lane's running weekly blocks by `Weekday` with `[block id=…]`, teacher and children by name, optionally one `lane` or `weekday`. With `date` it gives that day through `ScheduleDayResolver` (`MCPNotebookTools.resolveScheduleDay`): changes, turns in the room and the teacher's lane, who is out, the guide's planned lessons **with names** (`ScheduleLessonPlan.lessons`, all-adolescent ones inside his turn), the warnings via `ScheduleDay.Warning.text` (a child with another teacher: during a timed lesson by the 30-minute overlap rule, "Lucy T is with Morah Devora 9:50–10:20, during your 9:45 lesson."; for an untimed one, a group in its half, "…this morning."; since 2026-12-13 a child with two or more lessons in one half, "Simma Zweig has two lessons this morning: … at 9:45 and … at 10:45."), or "no school". Read-only; the Assistant never gets lesson names, MCP does |
| `set_timetable` (write, `.destructive`) | `TimetableService.replaceWeek`: a lane (by name, id or part of a name; `create_lane` makes a new person lane) gets its weekly blocks replaced from a day (default today), This Day and After style, so weeks already past read as they were and one-offs stay. Blocks name weekdays, `start`, `length_minutes` or `end`, title, note, `teacher` (a person lane or typed name) and `children` by name, matched as the block sheet matches typed names (2026-11-21): `StudentNameMatcher` over the class, then over the children who have left, who are refused ("has left the class") and never stand in the way of a name in the class; two children with one first name need the full name or the short name, and a name that only starts or sounds like a child's is refused naming the child it found. Times are school times: `1:15` without am/pm is the afternoon. Two-step: without `confirm` it reports what would end and start, every one-day change it would drop, and (for a `from` already past) that the days since then change too, and writes nothing; a bad block fails the whole call before any write |
| `change_schedule_day` (write) | one day only, through `TimetableService`: `cancel` (a one-off is removed), `change` (`edit(scope: .onlyThisDay)`, starting from that day's earlier change so changes add up), `add` (`addOneOff`), `out` / `back_in` (`setOut`), `undo` (one block's change, or with no block every change that day, which needs `confirm`). A block is named by `block_id` or by lane plus `block_start` / `block_title`, and a lane also finds the turns it teaches. A `block_id` not on that date is refused, saying which day it is on (bug hunt 2026-10-29). Refuses a day with no school and a room going out. Neither write tool saves through the service: both save on the view context so `SharedStoreOrphanGuard` shares the new rows |
| `year_plan` | `CDYearPlanEntry` — intentions with target dates, not calendar entries |
| `class_progress` view `pending` (was `students_pending`) | one lesson across the class, from the plan: every enrolled child with a planned (unsatisfied) or promoted `CDYearPlanEntry` for it, or an unpresented `CDLessonAssignment` naming her, with target date, `isBehindPace`, and the presentation's day, time and group; closes with who has had it (`CDLessonPresentation` or a presented assignment) and who has no plan. Every fetch is keyed on the lesson id — a handful of small queries, not a per-child scan |
| `class_progress` view `ready` (was `students_ready`) | the record-side counterpart: every enrolled child the record holds as `confirmedStudentIDs` on a presented `CDLessonAssignment`, or marked mastered, on a lesson whose successor in the same sub-area (`BlockingAlgorithmEngine.buildNextLessonCache`) is neither on her record nor on an open plan for her. `group_by` student or lesson, narrowed by `student`, `area`, `basis` (`either` / `confirmed` / `mastered`) and `include_almost_ready`; a sub-area whose `LessonProgressionRules` require practice holds a child at almost-ready while her own work on the lesson she just had is open. The by-lesson form closes each group with the literal `schedule_presentation` call for its ready children on the next school day. One `PresentationRecordIndex`, one work fetch, dictionary lookups from there |
| `update_year_plan_entry` (write) | one `CDYearPlanEntry`'s status and target date. A planned entry's new date moves it the way a drag on the year plan does (`YearPlanPacing.reschedule`, 2026-11-21): the later planned lessons in her sequence shift with it, keeping their spacing, and the reply counts them; a skipped entry just takes the date. Refuses promoted entries — the presentation carries the date once an entry reaches the calendar, so `reschedule_presentation` moves those — and refuses `promoted` as a status to set by hand, since promotion is `schedule_presentation` linking a real assignment |
| `skip_year_plan_entries` (write) | `StudentDeparturePlans.plannedEntries` + `skip` for one student, the same call the roster makes when a child is withdrawn; skips only `planned` entries and deletes nothing |
| `clear_year_plan` (write) | the same `StudentDeparturePlans.plannedEntries` + `skip`, scoped to one track (`sequenceGroupKey`, matched as `Area::Sequence`, `Area › Sequence`, or the sequence alone) and/or entries targeted before a day, two-step: without `confirm` it reports the count and lists the entries by track and writes nothing |
| `list_templates` | the reusable scaffolding the app keeps — the built-in meeting prompts and sample work with its steps — in one tool keyed by `kind` (`meeting`, `sample_work`; note templates retired 2026-11; custom meeting templates were taken out of the app on 2026-11-22, so meetings and this tool show only the built-in ones) |
| **Operations** | |
| `notebook_status` view `sync` (was `sync_status`) | `CloudKitSyncStatusService.shared` — health, last sync, pending uploads, and the terminal mirroring-delegate failure; plus `SyncEventLogger.shared`'s problems (all it keeps, up to 50, newest first, with repeat count and raw detail; since 2026-12-13) |
| `data_checks` | read-only, changes nothing: lists records that look wrong and that nothing repairs on its own, for the guide to look at — `history_lessons` (a child's `CDLessonPresentation` row filed under a different lesson than the given presentation it belongs to, left behind by Change Lesson before 2026-10-10; opening and saving the presentation moves its rows) and `early_birthdays` (birthdays before 1900, from an old CSV import reading a two-digit year as year 15) and, since 2026-11-21, `attendance_pairs` (attendance marks whose details don't fit the mark, such as a reason on a present mark or a return time on an absence, which a restore or an import can write; the mark stands, and its next change puts the details right, `CDAttendanceRecord.normalize`) and, since 2026-11-27, `lesson_files` (what the Mac's last weekly sweep of lesson files no record uses found, waited on, left alone as not downloaded and moved to the Trash, with sizes; read from this Mac's record of the sweep, `LessonFileOrphanSweep.lastReport`); and, since 2026-12-04, `library` (the lesson library's loose ends, `LibraryChecks`, also on Settings › Sync and backup › Library check: the same name in two strands, names in an area that are nearly alike, placeholder names, strands named almost alike, strand order against album page order for lessons with an album link, lessons planned in the next 7 school days with no pages by `LessonPlanDocument`, and notes for you that already have children's records (presentation records, plans and works on a lesson marked `isTeacherNote`, with the children and counts); each lists the lessons as `[lesson id=…] name, area › sub-area`; nothing is reordered or renamed); `check` runs one, otherwise all five. Added 2026-10-10 |
| `notebook_status` view `problems` (2026-12-13) | `SyncEventLogger.shared`'s problems merged with `ProblemLog.shared`'s (failed saves, backups and restores, Tide, ParentLocker, the notebook not opening, every error toast; reported through `ProblemReport` in `AppLogging.swift`, which the Assistant's shared files call and only the notebook installs), newest first, after the last failed launch's store error |
| `notebook_status` view `recent_writes` (was `recent_mcp_writes`) | `MCPWriteJournal` — every successful non-read-only call on this Mac, newest first: tool, the arguments it was made with (strings clipped, long arrays summarised), the receipt's first line, and the `[kind id=…]` citations parsed from it; `days` (default 7) or `since` / `until`, `tool`, `limit` 1–500. The review-or-undo call after a filing session |
| `create_backup` (write) | `AutoBackupManager.performManualBackup` — the `.manual` trigger, never change-gated and independent of the auto-backup switch, so a call always writes a `ManualBackup-<timestamp>` archive into the auto-backup folder and reports its path and size. The call to make before a bulk write |
| **Library clean-up** (plan "Library clean-up, safely", 2026-12-04; code in `Lessons/CleanUp/`) | Census files and undo lists live in the app's own `Documents/Backups/Library clean-up/`, never the backups folder the guide chose (which needs its own permission); the tools take plain `.json` names, never paths (`LibraryCleanUpFiles`) |
| `library_census` (read) | `LibraryCensus.take` through `LibraryCleanUp.census`: one row for every record that points at a lesson (presentations, plans, works and their check-ins, notes, year-plan entries, recall checks and what covered them, planning suggestions, Going Out trips, sample works, lesson files, parsha ties, prerequisite, related, derived-from and parent-story links, resources, stories and their reasons, project templates and weeks, old track steps, Up next's Not ready, held and moved marks, and strand picks), each with its children, date and state, plus every lesson's own row. Returns counts by kind, a SHA-256 fingerprint two identical censuses share, and what it leaves out on purpose; `save_as` keeps it as a file for `compare_census`. Changes nothing in the notebook |
| `compare_census` (read) | `LibraryCensusCompare.compare(before:after:mapping:)`: every row before must be there after, unchanged or moved to the lesson `merged` planned (chains followed), with the same children, date and state; a lesson link that becomes the kept lesson's own, or lands on a link already there, counts as joined; the merged-away lesson must be retired and forward to its twin; and each child's totals by kind must match. `after` may be `now`. Returns "All N records accounted for" or each problem in plain words |
| `merge_lessons` (destructive) | `LibraryCleanUp.plan` / `merge` over `LessonMergeService`. A dry run (the default) lists child by child what would move, what the kept lesson already has (both kept), links dropped, and notes (album page and main file handed over, year-plan entries the next launch's repair will mark given). A real run (`dry_run: false`) needs a backup made on this device in the last hour (`AutoBackupManager.lastBackupOnThisDevice`) and no unsaved edits in the context; it repoints every record by id, retires the lesson (filed under the reserved sub-area `Retired (merged)` in its area, `derivedFromLessonID` = the kept lesson; `LessonRetirement`), writes the undo list, saves once, then moves Up next's marks. Refused: the same lesson, a missing, retired or teacher-note lesson, a lesson another lesson draws on as its technique, an old parsha key with no tie yet |
| `undo_merge` (write) | `LibraryCleanUp.undo` from the undo list named: every change put back in reverse, each only if the field still holds what the merge wrote (a record changed since is left as it is and listed), the strand the merge made deleted if no lesson uses it, one save, then Up next's marks back. A second run puts back nothing |
| `rehearse_merge` (read) | `LibraryRehearsal.rehearse`: the latest backup this session made (`lastBackupResult`) restored records-only into an in-memory store on the notebook's own model (`BackupService.importRecordsOnly`; no preferences, launch flags, photos or iCloud), with its own Up next ledger seeded from the notebook's marks and its own temporary folder for undo lists. Runs the merges in order, compares, undoes them all and compares again; says whether the copy matched the notebook before the merges and, if not, lists up to 10 differences (changes since the backup, or records a backup can't carry as they are), leaving out the links a restore doesn't bring back (old project plans and track steps, `LibraryCensus.Kind.notRestored`) and saying how many of those the copy couldn't try. The notebook is never opened for writing |
| **Reference & progression** | |
| `student_record` section `tracks` (was `student_tracks`) | `SequenceStandingLoader` over the student's presentation rows: one line per lesson sequence she has started |
| `student_record` section `curriculum_map` (was `student_curriculum_map`) | `CurriculumMapLoader.snapshot` + `CurriculumMapEngine.cells(for:)` — the Class Grid's cells for one child (the per-child Three-Year View screen was replaced by the Learning tab 2026-12-04): Great Lessons, then every area with each key lesson's state (not presented / presented / chosen / repeated / mastered), dates, latest recall outcome, and the untouched-area list from `CurriculumMapSettings`. Sub-areas in the album's saved order; Year N counts school years from the configured start; a child's own copy of linked work counts, not a classmate's |
| `class_curriculum_map` | the same engine over every enrolled child, for one lesson (or the best state across one area), grouped by state and ordered by enrollment year — the names to hand to `schedule_presentation`. An exact area name is tried before a lesson name; Year N and linked copies as in `student_curriculum_map` |
| `class_progress` view `by_strand` (2026-12-04, plan "Library essentials", Step 7) | the Class Grid's By Strand view as text, from the same function that draws it (`ClassGridEngine.strandGrid` over `CurriculumMapLoader.snapshot`): for one area, its strands numbered in taught order with their lesson counts (notes for you and merged lessons are never in the snapshot), then a line per enrolled child (test students hidden, longest-enrolled first) with "3/8" per strand, lessons had by the Class Grid's ladder (a mastery mark counts). A star marks her current Up next strand, read as Up next reads it (`ClassGridStrandPicks.current` over `UpNextLoader.currentStrands`, upper elementary only), and the line ends with her next lesson in it or "no strand picked". Read only; a pick is `set_strand`. Tests: `ClassGridStrandsTests` |

Deletes are deliberately not exposed, with one exception:
`remove_student_from_work` takes a child off a work item, which on a linked
copy she owns means deleting that row. It is one of two tools that destroy
rows, so it is confirm-gated — a call without `confirm` only reports the
plan — and it never touches another child's completion.
`remove_lesson_attachment` (2026-10-25) deletes one lesson file's record
and is gated the same way; its file goes to the Trash, never straight off
the disk, and only when no other record uses it.
`discard_presentation` is the other: `reschedule_presentation(unschedule:
true)` only returns a plan to the planning list, so a regrouped presentation
used to leave its original behind; discarding is the planning list's own
delete (notes cascade with it), gated the same way, refused for anything
already given, and it returns any year-plan entry promoted into the plan to
`planned` rather than leaving it pointing at nothing. The gate is the
`confirm` flag, not a call count: a first call *with* `confirm: true`
deletes at once, and the preview call is offered rather than required, so a
caller who already holds the presentation id is not made to ask twice. Regrouping itself is
`update_presentation_roster`, which edits the group in place and refuses to
empty it. Edits change only the fields provided and report exactly what
changed.

Retiring, not deleting, is the pattern elsewhere: `skip_year_plan_entries`
can change hundreds of rows in one call and is deliberately *not*
confirm-gated, because every one of them is recoverable — the entries move
to `skipped`, `year_plan` still reads them back, and
`update_year_plan_entry` puts any of them to `planned` again. A girl who
re-enrols finds her year plan intact.
`clear_year_plan` is the scoped, previewed form of the same retirement —
one track, or everything targeted before a day — for a plan generated
against a sequence position a child never reached: a call without `confirm`
lists what would be skipped by track, and a second call with `confirm: true`
skips exactly that. Promoted entries are never touched by either.

**Coverage is deliberate and near-total.** The guide asked for the whole
notebook to be reachable — reads *and* writes, with nothing held back — so
guardian contact details and meeting notes are all in
scope; the features cut on 2026-11-21 and 22 (see **Retired**) are the one
exception, kept in the notebook but no longer exposed. Two boundaries survive that
decision, and neither is a gap to close:
no tool deletes a record outright except the confirm-gated three
(`remove_student_from_work`, `discard_presentation` and
`remove_lesson_attachment`, above), and `send_attendance_to_school` is the only tool
that sends anything outside the notebook. `mark_attendance` writes only through `CDAttendanceStore`, which
enforces `ClassroomPermissions` — an assistant's MCP session cannot write
what an assistant's app session could not.

Where the Core Data model carries columns the app never adopted, the tools
follow the app rather than the schema. `CDSupply.minimumThreshold`
is declared but unused (counted staples are deferred), and `isOnOrder` is
dormant, so `list_supplies` reports no reorder threshold and takes a `below`
count argument instead of inventing one.

**Entities deliberately not exposed.** `TransitionPlan`,
`TransitionChecklistItem`, `PrepChecklist`, `PrepChecklistItem`,
`PrepChecklistCompletion`, `Initiative`, `WorkCycleSession` and
`WorkCycleEntry` exist in the `.xcdatamodel` with **no Swift class and no app
code at all** — schema without a feature. There is nothing to fetch and
nothing that would ever write a row. `DevelopmentSnapshot` has an entity
class but nothing generates snapshots. Expose these only if and when the
features behind them are built. `NoteStudentLink`, `TodayAgendaOrder` and
`ClassroomMembership` are internal plumbing, and `WorkStep`,
`GoingOutChecklistItem` and `IssueAction` already surface through their
parents.

**App-level services.** `AutoBackupManager`
is reached through `AppDependencies`, which is injected into the SwiftUI
environment rather than resolvable from a static tool handler. `MCPAppServices`
is the one-slot locator that bridges the gap: `AppServicesLauncher`
registers the app's container just before `MCPServerService` starts, and
`makeTools(context:dependencies:)` hands the tool that needs it
(`create_backup`) a provider closure — nil before
startup and under tests, where they answer that the app is still starting,
or a container built on the in-memory stack when a test supplies one.
`notebook_status`'s sync view needs none of this because `CloudKitSyncStatusService` is a
singleton.

`find_lessons` + `record_presentation` are the pair that lets a guide
describe a presentation in prose and have it filed: the model names the
lesson from the curriculum, then writes the presentation with the group and
per-student observations linked to it. `record_presentation` takes the same
lifecycle path as the in-app capture review, so what it writes is
indistinguishable from a command bar capture — a plan waiting to be given is
completed rather than duplicated, and observations are deduplicated by body
and scope against the presentation they hang off. Its one divergence from
the in-app flow is deliberate: notes are stamped with the presentation's
date, not the moment they were written, because presentations filed this way
are often caught up in the evening or a day later. The per-student
decisions the capture review offers ride on each `student_observations`
item as `follow_up`: `practice` and `follow_up_work` (or `follow_up`) create one work item
per (presentation, child, kind), titled from `follow_up_detail` when given
(follow-up work from `follow_up_text` otherwise);
`re_present` puts the lesson back on the child's planning list unless a plan
naming her is already waiting; `ready_for_next_lesson` confirms her on the
presentation; `continue_observing` (or the older `needs_follow_up` flag)
sends the observation to the follow-up inbox. They are written by
`CaptureFollowUpPersistence`, the command bar's own follow-up code lifted out
of `CommandBarViewModel` so both paths share one implementation. The
`presentations` array is the evening-catch-up form: every item is resolved
before anything is written, each item is written without saving, and one
save covers the batch — a bad name in the fourth item leaves nothing behind
from the first three, and the error names the item (`presentations[3]: …`).

`class_progress`'s `mastery_candidates` view + `mark_mastered`'s `marks` array are the pair that
closes the gap a sequence standing shows as "0 mastered": recording a
presentation never marks mastery, and going back to assess is a separate
trip. Nothing about that is fixed by inferring a mark — a mark means the
guide assessed the child — so the read proposes and the write confirms.
The read gathers what the notebook already holds beside the presentation
(the guide's confirmation at capture, practice work that came back complete
or proficient, a recall check that found the lesson retained), ranks the
pairs by how much of it there is, cites each one, and hands back the exact
call to make. The guide's yes then covers the whole list in a single write.

The two curriculum-map tools are the Three-Year View over MCP. They read
nothing the screens do not: `CurriculumMapLoader` reduces the notebook to
value types, `CurriculumMapEngine` derives one cell per (child, lesson) —
a presentation makes it *presented*, work or practice following it makes it
*chosen*, three practice sessions or work past active make it *repeated*,
the mastery record (or the guide's confirmation on the presentation) makes
it *mastered*, and the latest recall check rings it — and both tools print
those cells. `student_record`'s `curriculum_map` section is the call for "what has Ora not had
yet" and for planning a child's next month: Great Lessons first (built from
the `greatLessonRaw` tag, story-format lessons preferred, never by name),
then every area at the chosen granularity (`keyLesson` by default: hand-
marked `isKeyLesson`, the first lesson of every sub-area, and the Great
Lesson stories), closing with the areas that have had no presentation inside
the guide's threshold. `class_curriculum_map` answers "who has not had the
distributive law" as names grouped by state, oldest cohort first, ready for
`schedule_presentation`. Neither judges: they report presence and absence
of records, and say so.

`class_progress`'s `pending` view is the planning-side counterpart: where the class map
reads the record (who has *had* a lesson), this reads the plan (who is *due*
for it). It is the call a guide makes when forming a group — one lesson in,
every enrolled child who still has it ahead of her out, each with her target
date, whether she is behind pace, and the scheduled presentation she is
already on, if any, with its day, time and the rest of the group. It used to
take one `year_plan` call per child. The three sources that make a child
pending are a planned entry the record has not answered, a promoted entry,
and an unpresented assignment with no entry behind it; the trailer names who
has had it and who has no plan, so the guide can see who could join.

`class_progress`'s `ready` view asks the same question from the record's end, and it is the
one the notebook could not answer at all before: at capture the guide tags a
child ready for the next lesson, and a mastery mark says it more strongly,
but neither mark went anywhere — the only way to say "soon" was to put a date
on it. The tool turns both into a queue. A child is in it when she is
confirmed or mastered on a lesson and the next lesson in the *same* sub-area
is neither on her record nor on an open plan for her; the practice gate the
Small Sequence Planner applies holds her at almost-ready, with the reason, so
the two surfaces never disagree about the same child on the same day. Grouped
by lesson it closes each group with the exact `schedule_presentation` call —
it proposes, and writes nothing.

The four curriculum tools exist so an AMI album can be reconciled with the
notebook without opening the app: `find_lessons` with `area` reads a whole
area or sub-area uncapped, each sub-area under its section headings
(`find_lessons` stops at 25 because it answers a different question), `create_lesson` adds what is missing, `update_lesson`
renames or refiles, and `reorder_lessons` makes the sub-area run in album
order. They all settle the two ordering columns exactly as a drag in the
scope map does — `orderInSequence` is the truth within a sub-area and
`sortIndex` is an area-wide index rebuilt from the sub-areas' saved order —
so nothing added this way floats to the top the way the single Add Lesson
form's zero-indexed lessons do. Three boundaries: an area is never created
(a typo would fork the map, so the refusal lists the areas that exist), a
lesson already filed under that sub-area with the same name is returned
rather than duplicated, and nothing is deleted — `reorder_lessons` carries
every unlisted lesson along after the listed ones. Renames are safe because
every presentation, plan, work item and note holds the lesson's id;
`CDLessonAssignment.lessonTitleSnapshot` keeps the old name, as it does
after an in-app rename. The sub-area order itself is the strands' places
(`CDStrand.orderIndex`, schema 26, so it syncs and survives a rename), with
the copy in `FilterOrderStore` (a synced preference since 2026-11-09) still
written for older builds and placing the unfiled lessons; it is the order a
whole-area listing groups in.

The two album tools are the exception to the `[kind id=<uuid>]` convention:
album pages aren't Core Data records and have no id, so they cite
`[albumPage album="<file>" page=<n>]`. `albums` view `page` takes that same
album/page pair, so a citation can be followed without re-searching. Both
go through `Albums/Search/AlbumCorpusLookup.swift`. They read the album index rather than Core Data, so
they don't take the context provider; if the guide hasn't chosen an albums
folder yet they say so instead of returning an empty result.

All handlers run on the main actor against
`AppBootstrapping.getSharedCoreDataStack().viewContext` (the sanctioned
entry point for non-SwiftUI code), taking an injectable context provider so
tests use an in-memory stack.

## The lesson loop (2026-11-21, plan "Cut unused features and close the lesson loop")

The pieces Claude uses to close the loop on a day's lessons (the app has the same rules; `docs/Plans/Plan - Cut unused features and close the lesson loop.md` has the decisions):

- **Quick notes.** The app's quick note (Today's "Given — Quick Note", File ▸ Quick Note on the Lesson ⌃⌘J) saves an ordinary `CDNote` linked to the presentation (`lessonID`, `lessonAssignment`) and its children, tagged **`to fill in`** (`QuickNote.tagName`; the stored tag is `to fill in|Orange`). No schema field: the tag is the marker. `schedule_for_range` view `unrecorded` lists the notes still carrying it, with ids. **`update_observation` drops the tag when it replaces the note's words** (not when it changes only tags or other fields), so a note written out in full leaves the list.
- **Practice comes back before the next lesson.** Since 2026-12-04 (plan "Lessons essentials", step 8) `record_presentation` makes no check-in, like every other way of recording; a check-in the guide set comes back before the next lesson. Planning, rescheduling earlier, or adding children to a later lesson (`schedule_presentation`, `reschedule_presentation`, `update_presentation_roster`) moves the earliest open check-in on her earlier work in that sequence to the school day before it, unless one already falls by then; a due-date check, a done one, and a time-only reschedule move nothing, and nothing moves to before the next school day after the work was set. This is `PracticeCheckInTiming` (`Work/Support/`), shared with the app.
- **Warnings.** `schedule_presentation`, `record_presentation` and `update_presentation_roster` (when it adds children) end with one plain line per child still practicing an earlier lesson in the sequence: "Ora L still has practice open on The Distributive Law (since Nov 2)." Only a warning. `WorkToShowFirst` falls back to the lessons' sub-area order when `orderInSequence` ties, so a sequence left at order 0 still warns.
- **Recording a plan.** `record_presentation`'s `planned_presentation_id` files against a named plan (see its row).
- **The 3:45 chat.** A Claude scheduled task, "End of the school day", runs at 3:45 pm on school days (made in the Claude app after Phase 6; it runs while the app is open, and when it next opens if it was closed). It calls `schedule_for_range` with `view: "unrecorded"` and asks what happened to the day's lessons, then makes the calls the view's "To settle these:" list names. It only works with these views and arguments once the Mac runs the build that has them (`Scripts/install_release.sh`); until then it falls back to today's plan alone.

## Retired

`tools/call` with one of these names answers one plain sentence (an error result, so
the caller knows nothing ran) saying where it went; the table is
`MCPNotebookTools.retiredTools` (`MCPRetiredTools.swift`), served by
`MCPRequestHandler`, and `MCPToolRegistryTests` asserts every name answers (46 retired names since the 2026-11-22 cut). A name that
never existed is still an unknown-tool error. Nothing here is listed in `tools/list`.

| Retired name | Now |
|---|---|
| `student_attendance`, `student_curriculum_map`, `student_meetings`, `student_observations`, `student_presentation_history`, `student_tracks`, `student_work` | `student_record` with `sections: ["attendance"]`, `["curriculum_map"]`, `["meetings"]`, `["observations"]`, `["presentation_history"]`, `["tracks"]`, `["work"]` |
| `classroom_snapshot` | `list_students` with `view: "snapshot"` |
| `sync_status`, `recent_mcp_writes` | `notebook_status` with `view: "sync"`, `"recent_writes"` |
| `search_albums`, `get_album_page`, `album_marks` | `albums` with `view: "search"`, `"page"`, `"marks"` |
| `students_pending`, `students_ready`, `mastery_candidates`, `presentations_missing_observations` | `class_progress` with `view: "pending"`, `"ready"`, `"mastery_candidates"`, `"missing_observations"` |
| `list_open_follow_ups` | `list_todos` with `view: "open_follow_ups"` |
| `list_guardians` | `families` with `view: "guardians"` (or no view) |
| `scheduled_meetings` | `schedule_for_range` with `view: "meetings"` |
| `list_lessons_by_area` | `find_lessons` with `area` (and `sub_area`) |
| `list_supplies`, `adjust_supply`, `mark_supplies`, `list_orders`, `add_order_items`, `update_order_items` | nothing: Restock was taken out of the app on 2026-12-10; its staples and needs are kept |
| `draft_parent_report`, `record_parent_communication`, `parent_communications` | none: Parent Reports was taken out of the app on 2026-11-21; its records are kept. `families` still lists the guardians |
| `recall_checks` | none: Lesson Recall was taken out on 2026-11-21; past checks are kept and still show in `student_record` and `class_curriculum_map` |
| `list_projects`, `project_detail`, `update_project`, `add_project_session` | none: Projects was taken out on 2026-11-21; its records are kept |
| `book_club` | none: Book Club was taken out on 2026-11-21; its records are kept |
| `community_topics`, `update_community_topic` | none: Community topics was taken out on 2026-11-21; its records are kept |
| `list_issues`, `update_issue` | none: Issues was taken out on 2026-11-21; its records are kept |
| `list_resources`, `list_procedures`, `list_stories`, `list_going_outs`, `update_going_out` | none: Resources, Procedures, Stories and Going Out were taken out on 2026-11-22; their records are kept |
| `list_reminders` | none: Apple Reminders sync was removed (Phase 1); to-dos live in Tide |
| `classroom_jobs`, `assign_job` | none: Classroom Jobs was removed (Phase 2) |
| `practice_sessions` | none: practice is recorded as work check-ins (Phase 2); `student_record` with `sections: ["work"]` and `work_detail` show them |

Two views were taken out of a combined read tool the same way. Asking for one answers with a plain sentence saying so (`MCPNotebookTools.retiredViews`, in `MCPRetiredTools.swift`), not the general "Pass view: one of…" list: `class_progress` view `recall` (Lesson Recall, 2026-11-21) and `families` view `communications` (Parent Reports, 2026-11-21).

Skills and prompts that name a retired tool should be updated to the new call; on
2026-11-04 `~/.claude/skills/` and the repo's `.claude/skills/` had none (the
`update_project` they mention is Tide's).

## Example calls

Arguments as a client sends them in `tools/call`. Names resolve the way
every tool resolves them — a student by first name, full name, nickname, or
id; a lesson by id or by exact then unique-partial name — and a miss or an
ambiguity comes back as a tool error naming the candidates.

```jsonc
// Put a lesson on the calendar at a time. Without "time" it takes its place
// in that day's morning half — which is how presentations are normally
// planned, an order within a half rather than a timetable — and the receipt
// then says "in the morning" instead of inventing a clock time.
{"name": "schedule_presentation", "arguments": {
  "lesson": "The Distributive Law of Multiplication",
  "student_names": ["Ora", "Etty Klein"],
  "date": "2026-09-14", "time": "10:30"}}
// → Scheduled [presentation id=…] The Distributive Law of Multiplication — Ora Levi, Etty Klein on 2026-09-14 at 10:30.

// Re-time a plan on the day it already has; add "date" to move the day too.
{"name": "reschedule_presentation", "arguments": {
  "presentation_id": "6121E630-…", "time": "13:15"}}
// → [presentation id=…] The Distributive Law of Multiplication stays on 2026-09-14, now at 13:15.

// "Has Ora ever had the checkerboard?" — dated presentations plus her
// presentation record for the lesson, so a checklist mark still counts.
{"name": "student_record", "arguments": {
  "student_name": "Ora", "sections": ["presentation_history"], "lesson": "Checkerboard"}}
// → Presentations of Checkerboard for Ora Levi (1): … / Presentation record of Checkerboard: mastered; …

// Everything since a date, past the default ten.
{"name": "student_record", "arguments": {
  "student_name": "Ora", "sections": ["presentation_history", "work"], "since": "2026-06-01", "limit": 200}}

// Who is due for a lesson — the group-forming query.
{"name": "class_progress", "arguments": {"view": "pending", "lesson": "Checkerboard"}}
// → [lesson id=…] Checkerboard — Math › Multiplication — pending for 4 of 22 enrolled child(ren):
//   - [student id=…] Ora Levi — target 2026-09-05 (behind pace) — not on the calendar
//   - [student id=…] Etty Klein — target 2026-09-19 — scheduled 2026-09-14 at 10:30 with Dalia Roth [presentation id=…]
//   …

// Who is ready for what — the same question from the record's end.
{"name": "class_progress", "arguments": {"view": "ready", "group_by": "lesson", "area": "Math"}}
// → [lesson id=…] Distributive Law — Math › Laws — ready (2): Avital Beyderman, Etty Krinsky; almost ready (1): Ora Levi (practice on Commutative Law not yet complete)
//   To schedule: {"arguments":{"date":"2026-09-14","lesson":"…","student_names":["Avital Beyderman","Etty Krinsky"]},"name":"schedule_presentation"}
//   Already given (12): … / No plan for it (6): …

// Discard a plan. Without "confirm" this only reports; with it, the
// presentation is deleted in this call — no second call needed.
{"name": "discard_presentation", "arguments": {
  "presentation_id": "6121E630-…", "confirm": true}}
// → Discarded. [presentation id=…] Checkerboard — scheduled 2026-09-14 — Ora Levi …
```

## Claude Desktop setup

1. In the app: Settings → AI Features → Claude Desktop → enable
   **Allow Claude Desktop Access**.
2. In `~/Library/Application Support/Claude/claude_desktop_config.json`:

   ```json
   {
     "mcpServers": {
       "cosmic-daybook": {
         "command": "/Users/dannydeberry/Developer/Cosmic Daybook/Scripts/mcp/cosmic-daybook-mcp"
       }
     }
   }
   ```

3. Restart Claude Desktop. When the server isn't listening, the bridge
   launches the app backgrounded (`/Applications/Cosmic Daybook.app` when
   installed, see above), as an MCP-only launch (no main window;
   it quits about ten minutes after the last Claude session disconnects) —
   but only when no copy is running already (found by bundle id through
   `lsappinfo`; a running copy is waited for instead, never duplicated)
   and `~/.cosmic-daybook/enabled` exists, which the app keeps in step with
   the toggle in step 1 (`MCPEnabledMarker`, from
   `MCPServerService.applySettings`). A copy stopped in the debugger
   (`ps` state `T`), whether it is merely running or holding the port, is
   reported with its pid instead of being waited on or relayed to. Set
   `COSMIC_DAYBOOK_NO_AUTOLAUNCH=1` in the server's `env` to never launch.
   `Scripts/mcp/test-cosmic-daybook-mcp.sh` checks these decisions, and the
   reconnect after the app quits mid-request, against a copy of the bridge
   on a test port, without touching the app.

The same bridge works for Claude Code:
`claude mcp add cosmic-daybook -- "/Users/dannydeberry/Developer/Cosmic Daybook/Scripts/mcp/cosmic-daybook-mcp"`.
The repo also carries a project-scope registration in `.mcp.json`, so Claude
Code sessions opened in this repository pick the server up automatically
(each client asks once for approval to use a project-scope server). The
app-side toggle in step 1 must still be on, or every client sees the
bridge's "not listening" error.

Note that Claude Desktop re-writes `claude_desktop_config.json` while it
runs; edit it only while Claude Desktop is quit, or the `mcpServers` entry
can be lost.

## Security posture

- Default off; enabling it is an explicit choice in Settings, and the pane
  states that discussed data reaches Anthropic.
- The listener binds `127.0.0.1` only and rejects any connection whose
  first line is not the correct `AUTH` token, so other local users and
  processes that cannot read `~/.cosmic-daybook/mcp.token` (`0600`) get
  nothing. Same-user processes could read the token — but they already
  have equivalent reach on a single-user Mac; this is not a new boundary.
- Claude Desktop prompts the teacher before each tool call; the write
  tools (observations, student edits, meeting entries, follow-ups) all go
  through the app's normal save paths (CloudKit mirroring, follow-up
  inbox, student links all behave as if entered in-app); the only
  destructive tool, `remove_student_from_work`, refuses until re-called
  with `confirm: true`, as `remove_lesson_attachment` does. A lesson file is
  read only from a folder the guide granted in Settings › Claude Desktop or an
  album folder, and never from `~/.cosmic-daybook/` or the app's container.

## Testing

- `Cosmic Daybook Tests/Services/MCPServer/MCPRequestHandlerTests.swift`
  — protocol conformance (version negotiation, ping, tool listing/calls,
  error taxonomy, parse errors).
- `Cosmic Daybook Tests/Services/MCPServer/MCPNotebookToolsTests.swift`
  — tools against an in-memory stack (roster, scoped note reads, the
  observation write path, ambiguity handling).
- `Cosmic Daybook Tests/Services/MCPServer/MCPMeetingToolsTests.swift`
  — meeting entries, follow-up todos, goal resolution, and the open
  follow-ups listing.
- `Cosmic Daybook Tests/Services/MCPServer/MCPPresentationToolsTests.swift`
  — lesson lookup ranking, the presentation write (planned-lesson reuse,
  same-day idempotency, observation linking and dating), and its refusals.
- `Cosmic Daybook Tests/Services/MCPServer/MCPMasteryToolsTests.swift`
  — `mark_mastered`: an MCP mark and a checklist mark read identically to
  `SequenceStandingLoader`, the row is mutated rather than duplicated, the
  refusal for a child with no presentation on record writes nothing, and
  today-default versus back-dated assessment.
- `Cosmic Daybook Tests/Services/MCPServer/MCPMasteryBatchToolTests.swift`
  — the `marks` batch: two lessons for two children in one call, an
  unrecorded child in the second item leaving every row untouched, the
  single form and `marks` together refused, and an empty array refused.
- `Cosmic Daybook Tests/Services/MCPServer/MCPMasteryCandidatesToolTests.swift`
  — `class_progress` view `mastery_candidates`: a confirmed unmarked child listed with her day, an
  already-marked pair, a never-presented lesson and a withdrawn child all
  kept out, completed practice work standing as evidence on its own,
  `group_by: lesson` gathering the names, `area` and `limit`, and the
  closing JSON parsing and feeding straight back into `mark_mastered`.
- `Cosmic Daybook Tests/Services/MCPServer/MCPCurriculumToolsTests.swift`
  — the curriculum tools: uncapped listing, create (append, after-anchor,
  idempotency, area refusal), rename and move, partial
  reorder carrying unlisted lessons, and store routing on a split stack.
- `Cosmic Daybook Tests/Services/MCPServer/MCPPlanningEditToolsTests.swift`
  — discard (preview, confirmed delete with note cascade and year-plan
  entry restored, refusal when given), roster edits and their refusals,
  and `clear_year_plan` scoped by track and date, previewed then applied.
- `Cosmic Daybook Tests/Services/MCPServer/MCPScheduleToolsTests.swift`
  — the calendar tools, including the `time` argument on
  `schedule_presentation` and `reschedule_presentation` (default morning
  slot, `HH:MM` placement, time-only re-timing, malformed times refused).
- `Cosmic Daybook Tests/Services/MCPServer/MCPRepeatGuardToolsTests.swift`
  — the regive guard on both write tools: per-child dates in the refusal and
  nothing written, `second_pass` flagging the earlier record, `review`
  leaving it alone, a purpose with nothing to explain, an unknown purpose, a
  non-school day, a batch refused whole for one repeat, and the same-day and
  planned-lesson exemptions.
- `Cosmic Daybook Tests/Services/MCPServer/MCPPresentationHistoryToolsTests.swift`
  — `student_record` section `presentation_history`: the default cap and what it says when it
  holds rows back, `limit`, `since`, and the `lesson` filter reading the
  presentation record beside the dated rows, and the ordinal-and-purpose
  suffix on a lesson given more than once.
- `Cosmic Daybook Tests/Services/MCPServer/MCPPendingStudentsToolTests.swift`
  — `class_progress` view `pending`: planned, promoted and calendar-only children, behind
  pace, the group on a scheduled presentation, the given / no-plan trailer,
  and a withdrawn child kept out.
- `Cosmic Daybook Tests/Services/MCPServer/MCPReadyForNextToolTests.swift`
  — `class_progress` view `ready`: both groupings, the closing `schedule_presentation`
  call decoded rather than pattern-matched (right lesson, right names, a day
  school is in), the `basis` / `include_almost_ready` / `student` / `area`
  filters, the empty-queue sentence, and a withdrawn child kept out. The
  queue's own rules are pinned separately in
  `Cosmic Daybook Tests/Planning/ReadyForNextEngineTests.swift`.
- `Cosmic Daybook Tests/Services/MCPServer/MCPPresentationOutcomeToolsTests.swift`
  — the `follow_up` decisions on `record_presentation` (work items, the
  re-present plan, confirmation, the inbox flag, an unknown value refused)
  and the `presentations` batch (one receipt per lesson, all-or-nothing,
  the failing item named).
- `Cosmic Daybook Tests/Services/MCPServer/MCPAppServiceToolsTests.swift`
  — `create_backup` through a container built on the in-memory stack: the
  still-starting refusal when none is registered, and an archive written and cited.
- `Cosmic Daybook Tests/Services/MCPServer/MCPObservationBatchToolsTests.swift`,
  `MCPFollowUpGuardToolsTests.swift`, `MCPAttendanceBatchToolsTests.swift`
  — the duplicate guards and `force` on `create_observation` and
  `add_follow_up`, the `notes` batch, and `students` / `mark_all_present`
  on `mark_attendance`, each all-or-nothing on name resolution.
- `Cosmic Daybook Tests/Services/MCPServer/MCPDateRangeReadToolsTests.swift`
  — `since` / `until` on the observation, meeting and practice
  reads: a note beyond `days_back`'s reach, `until` excluding newer rows,
  `since > until` refused, and old arguments unchanged.
- `Cosmic Daybook Tests/Services/MCPServer/MCPWriteJournalToolsTests.swift`
  — the journal round-trip in a temporary directory (newest first, window
  and tool filters, a malformed line skipped, the cap rewrite keeping the
  newest half) and `notebook_status` view `recent_writes` over a seeded journal; the handler
  suite covers what is journaled (a write's success with parsed citations
  and clipped arguments) and what is not (reads, errors).
- `Cosmic Daybook Tests/Services/MCPServer/MCPLibraryCleanUpToolTests.swift`
  — `merge_lessons` is a dry run by default and changes nothing; a real run
  without the app is refused with nothing changed; the service's refusals
  come back as their own sentences; the one-hour backup window; file names
  only, never paths; `rehearse_merge`'s refusals; `library_census`'s reply.
  The merge itself: `Cosmic Daybook Tests/Lessons/CleanUp/` (census, merge,
  undo and the safety checks, on `LibraryCleanUpFixture`).
- `MCPToolRegistryTests` also pins the tool count, the exact non-read-only,
  destructive and open-world sets (open-world: `send_attendance_to_school`
  only). `MCPSendAttendanceToolTests` runs that tool over the ParentLocker
  sync's fake site: a preview writes nothing, a send records the day once
  and keeps the sign-in out of the reply, a Debug build only previews, and
  the email method is refused; plus `attendance_for_day`'s ParentLocker line.
- Launch and lifecycle: `Cosmic Daybook Tests/AppCore/AppLaunchModeTests.swift`
  (which arguments make an MCP-only launch), `MCPIdleQuitPolicyTests.swift`
  (when that launch quits: clients and windows, cancel and re-arm, the full
  interval), and `Services/MCPServer/MCPEnabledMarkerTests.swift` (the
  bridge's marker, created and removed with the toggle), and
  `QuitReplyGateTests.swift` (the quit's reply comes by its deadline even
  while main-actor tasks are starved, and only once). The AppKit wiring
  (`MCPIdleQuitController`, the Dock-click reopen) is checked by hand.
- The bridge's launch decisions: `Scripts/mcp/test-cosmic-daybook-mcp.sh`
  runs a copy of the bridge on port 43199 with a fake bundle id, a temporary
  marker directory, fake `lsappinfo` / `open` and dummy processes (`nc -lk`,
  `sleep`, `kill -STOP`): launch once, no launch with access off, no second
  copy beside a starting one, stopped copies and stopped port holders
  refused, `COSMIC_DAYBOOK_NO_AUTOLAUNCH`, relaunch after an idle quit, and an
  installed copy launched by path (a temporary folder stands in for
  `/Applications`). It refuses to run a copy that still names the real port,
  bundle id, `~/.cosmic-daybook` or `/Applications`.
- End-to-end smoke test from a shell (app running, toggle on):

  ```bash
  printf '%s\n%s\n' \
    '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"smoke","version":"0"}}}' \
    '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' \
    | COSMIC_DAYBOOK_NO_AUTOLAUNCH=1 "/Users/dannydeberry/Developer/Cosmic Daybook/Scripts/mcp/cosmic-daybook-mcp"
  ```


## Working notes from CLAUDE.md

Moved verbatim from `Cosmic Daybook/CLAUDE.md` on 2026-10-02 so that file keeps only the rules every session needs. Dates in the notes are when each change landed.

### MCP Server (Claude Desktop)

- macOS-only: the app embeds an MCP server (`Services/MCPServer/`) on loopback TCP `127.0.0.1:43117` with an `AUTH <token>` preamble (token at `~/.cosmic-daybook/mcp.token` via a scoped entitlement exception). Unix sockets don't work here: the sandbox can't bind them outside the container, and container paths trip macOS container-protection TCC for external clients. `Scripts/mcp/cosmic-daybook-mcp` bridges to Claude Desktop's stdio transport via `nc`. See `docs/Technical notes/MCP_SERVER.md`.
- Toggle: Settings → Intelligence → Claude Desktop (`UserDefaultsKeys.aiMCPServerEnabled`, default off). Lifecycle: `MCPServerService.shared`, started by `AppServicesLauncher` with the other app-wide services, once per process.
- **MCP-only launch (2026-09-25):** the bridge launches the app — `/Applications/Cosmic Daybook.app` by path when installed (`Scripts/install_release.sh`, since 2026-09-26), else `open -b`, which may pick any Xcode build — only when no copy is running (`lsappinfo`, by bundle id) and `~/.cosmic-daybook/enabled` exists (`MCPEnabledMarker`, kept in step with the toggle by `MCPServerService.applySettings`); that launch carries `-CosmicDaybookMCPAutolaunch YES` (`AppLaunchMode`), comes up with no main window (`.defaultLaunchBehavior(.suppressed)`, decided once in `CosmicDaybookApp.init`), starts the services from `AutoBackupAppDelegate`, and quits normally ~10 min after the last client disconnects and the last window closes (`MCPIdleQuitController` / `MCPIdleQuitPolicy`); a Dock click opens the main window. Normal launches get none of it. Details in `MCP_SERVER.md`.
- **56 tools since the 2026-11-21 and 22 cuts** (64 from 2026-11-04, when round-two Simplify grouped them by subject and dropped the retired features' tools; a retired name answers with a sentence, `MCPNotebookTools.retiredTools`, table above). Before that: **97 tools covering the whole notebook, reads and writes** (89 on 2026-09-23, `mark_supplies` added 2026-10-03, `data_checks` 2026-10-10, `send_attendance_to_school` 2026-10-12, the one open-world tool, `set_timetable` and `change_schedule_day` 2026-10-23, `attach_file_to_lesson`, `list_lesson_attachments` and `remove_lesson_attachment` 2026-10-25; `MCPToolRegistryTests` pins the count) — the deliberate goal is that anything the guide can see or change in the app is reachable over MCP. `docs/Technical notes/MCP_SERVER.md` has the full table; the domain files are `MCPNotebookTools+{Reads,Writes,ObservationBatch,FollowUps,Lessons,CurriculumSupport,CurriculumReads,CurriculumWrites,CurriculumOrdering,Presentations,PresentationSchema,PresentationHistory,PresentationEdits,Mastery,MasteryCandidates,Meetings,MeetingReads,MeetingScheduling,Schedule,ScheduleWrites,Work,WorkWrites,WorkRemoval,Practice,Attendance,Todos,Families,Communications,Classroom,Jobs,Supplies,Orders,OrderWrites,Projects,Issues,Reference,Library,Planning,Timetable,TimetableWrites,YearPlanWrites,YearPlanClearing,AlbumMarks,SyncStatus,DataChecks,CurriculumMap,PendingStudents,ReadyForNext,AppServices,WriteJournal,PresentationResolution,RepeatGuard,SchoolCalendar,LessonAttachments,LessonAttachmentReads}.swift`.
- **Lesson files and the folder grant (2026-10-25, plan "Lesson file attachments").** The app is sandboxed, so `attach_file_to_lesson` reads a path only inside a folder the guide granted in Settings › Claude Desktop › Folders Claude can attach files from (`ClaudeDesktopFolderList`, Mac only; security-scoped bookmarks under `AI.mcpAttachFolderBookmarks`, kept out of iCloud preference sync and of Move Settings, backed up with `.unionArray`) or one of her album folders (resolved straight from `Albums.folderBookmarks`, never from `AlbumLibrary.shared`, which has no folders open when the bridge launches the app with no window). `MCPAttachFolders.allowedRoots` remakes stale bookmarks; `Access.withReadAccess` starts access to the folders for the one call and stops it after. The path rules are platform-neutral in `PathContainment` (home injectable for tests): `~` is the real home (`getpwuid`, not the container), the file and each folder go through `realpath(3)` so `..` and symbolic links can't lead out, a folder contains a path only up to a "/" (`YYLI` doesn't contain `YYLI2`), and `~/.cosmic-daybook/` (the MCP token) and the app's own container are refused even inside a granted folder: the sandbox would let the app read both, so this check is what keeps them out. A file can change between that check and the read (swapped for a link that leads out), so `withReadAccess` also hands the tool a `Recheck`: the tool runs it on the file `validate` resolved, and `LessonAttachmentService.add` / `replace` run it (`confirmingSource`) on the very file they copy, right before the copy (replace also before its comparison). What remains is the moment between that last check and the copy itself. Nothing in a granted folder is indexed. The service's own transaction undoes a failed save, so these tools aren't wrapped in `undoingOnFailure`. Tests: `MCPLessonAttachmentToolsTests` (every argument read back from the store), `MCPLessonAttachmentPathTests` (each refusal writes nothing) and `MCPLessonAttachmentJournalTests` (journal and the list suffix), all on the iOS simulator.
- **Annotations (2026-09-10):** every `MCPToolDefinition` carries an `MCPToolAnnotations` (`.readOnly` / `.write` / `.idempotentWrite` / `.destructive`, no default) that `tools/list` emits as the spec's `annotations` object; `MCPToolRegistryTests.annotationsClassifyEveryTool` pins the non-read-only and destructive sets as literals — add a new tool's name there. Catalogue bytes are paid on every connection: batch tools strip descriptions from their array-item copy via `JSONValue.withoutDescriptions`, and descriptions state behaviour (dedup, refusals, confirm) rather than which in-app control they mirror — that belongs in `MCP_SERVER.md`.
- **Write journal (2026-09-10):** `MCPRequestHandler`'s `onWrite` hook records every successful non-read-only call (by annotation) that did not mark itself a preview or no-op (`MCPCallOutcome.markNothingWritten()`, a task-local the handler binds per call — call it in any new confirm-gated preview or "nothing changed" return) into the `MCPWriteJournal` actor — `<Application Support>/MCP/writes.jsonl`, capped at 2 MB — and `recent_mcp_writes` reads it back with the `[kind id=…]` citations parsed from each receipt. Provenance deliberately lives here and not on entity fields: `CDNote.reportedBy` / `reporterName` mean guide-versus-assistant and the export's speaker, so stamping them would mislabel the guide's own dictated notes.
- **Write safety (2026-09-29):** a write that can refuse an argument after applying an earlier one runs inside `undoingOnFailure(context)` (`MCPNotebookTools.swift`, built on `MCPWriteScope` and `ContextMutationTransaction` since 2026-10-11), so a refusal never leaves a half-edit pending in the shared view context and undoes only the tool's own changes, never the guide's unsaved edits (no `rollback()`); every save result is checked (`mark_mastered`, `RolloverService.apply` now throw); a failed `create_backup` is `isError: true`. History reads with a rolling `days_back` default take their floor from `DayWindow.floor(daysBack:now:)`: `since` replaces the window, `until` alone moves it to end there. Turning the server off cancels every connection, and a loop never dispatches another line once stopped.
- **Batch forms and duplicate guards (2026-09-10):** `record_presentation` takes a `presentations` array, `create_observation` a `notes` array, `mark_attendance` a `students` array or `mark_all_present`. Every batch resolves every name before writing anything and lands in one save. `create_observation` and `add_follow_up` report an identical record from the same day (same trimmed body/title, same students) instead of filing it again; `force: true` overrides. The history reads (`student_observations`, `student_meetings`, `practice_sessions`, `recall_checks`, `presentations_missing_observations`) take a `since` / `until` window through the shared `DayWindow` helper in `MCPNotebookTools.swift`; an unset end stays unbounded so old arguments return exactly what they did. **The regive guard (2026-09-11):** `schedule_presentation` and `record_presentation` refuse a lesson a named child already has on record — read through `PresentationRecordIndex`, days strictly before the one asked for plus undated marks — unless the call carries `purpose` (`second_pass`, which also flags her latest presented assignment `needsAnotherPresentation`, or `review`); either purpose writes its line as the first line of the new record's `notes`, which `student_presentation_history` reads back as "(2nd time; second pass)", and the capture review's own "re-present" decision now writes the same pair. Same-day re-files and plan completions are exempt, and `schedule_presentation` also refuses days `SchoolCalendarService` says school is out, exactly as `schedule_meeting` does. The shared pieces live in `MCPNotebookTools+RepeatGuard.swift`. **WatchList (2026-09-11):** `Students/Watching/` derives one per-child "Watching" list — never persisted, no model change — from flagged notes, open todos whose title begins with "Watch" and name a child, and active focus items (`WatchListBuilder` is the pure rule, `WatchListFetcher` the reader, `WatchListActions.clear` the one way to unflag / complete / resolve a row); it is drawn on the student overview and, for rows raised in the selected week, on Today, and `list_open_follow_ups` with `watching_only` prints exactly it while `resolve_follow_up` can now clear a note's flag.
- Read tools follow one set of conventions (`[kind id=<uuid>]` citations, diacritic-insensitive student resolution). `find_lessons` names a lesson from the curriculum (exact name > partial name > area/sequence) and refuses to guess between candidates.
- **Three-Year View (2026-09-09):** `student_record` section `curriculum_map` / `class_curriculum_map` read the same `CurriculumMapEngine` cells the two screens draw (`CurriculumMap/`). The ladder — presented → chosen → repeated → mastered, ringed by the latest recall check — is pinned by `CurriculumMapEngineTests`; change it there, not in a tool. `Lesson.isKeyLesson` (schema 6, backup v25) plus the first lesson of every sub-area and the Great Lesson stories are the default rows; `create_lesson`/`update_lesson` take `is_key_lesson`. `students_pending` (2026-09-10) is the plan-side counterpart of `class_curriculum_map`: one lesson in, every enrolled child still due for it out, with target date, pace, and the scheduled presentation she is already on — the group-forming query that used to take a `year_plan` call per child. `students_ready` (2026-09-11) is the record-side queue: every child confirmed at capture or marked mastered on a lesson N whose next lesson N+1 in the same sub-area is untouched — neither given to her nor on a plan for her — built by `ReadyForNextEngine` over `PresentationRecordIndex` and `BlockingAlgorithmEngine.buildNextLessonCache`, gated by the Small Sequence Planner's practice rule, and closing each by-lesson group with the literal `schedule_presentation` call. It proposes and never writes.
- **Curriculum editing (2026-09-09):** `find_lessons` with `area` (uncapped; since 2026-09-11 each sub-area is banded under `Section:` headings via `LessonSectionGrouping`, the only MCP read of `CDLesson.section`; since 2026-11-09 each section sits where its earliest lesson falls and unsectioned runs sit in place under `No section`, with no stored section order), `create_lesson`, `update_lesson`, `reorder_lessons`. Ordering has two columns and they mean different things: `orderInSequence` is the truth within a sub-area (the `sequence` string); `sortIndex` is a derived area-wide index the area view sorts on, rebuilt by walking the sub-areas in `FilterOrderStore`'s saved order (a synced preference since 2026-11-09; device-local UserDefaults before, still read as a fallback). Every tool write renumbers the first and rebuilds the second exactly as `LessonsRootViewReordering` does after a drag — helpers in `+CurriculumSupport`. Areas are never created by a tool; sub-areas are. `create_lesson` is idempotent on folded name within a sub-area (the best-effort track call it made afterwards went with the track entities at schema 23).
- **Every write goes through the same service the in-app control uses**, never straight to Core Data: `create_observation` → the `LogObservationIntent` save path; `record_presentation` → the command bar's `saveCaptureProposal` (`LifecycleService.recordPresentation` + `PresentationOutcomePersistenceService.persistObservations` + `CaptureFollowUpPersistence.persist`, the per-child decisions — practice, follow-up work, re-present, ready, keep observing — lifted out of `CommandBarViewModel` so the command bar, MCP and the presentation sheet's Done — `PresentationSessionCommit`, see `docs/Plans/Plan - Present a lesson.md` — share them), so it completes a matching planned presentation instead of duplicating it, treats the same lesson/students/day as an edit, and dates its notes to the presentation rather than the moment of writing; `update_student` / `update_observation` → `StudentRepository` / `NoteRepository`; `create_meeting_entry` → `MeetingDraftModel.complete`'s shape (meeting + goals as `FocusItemService` items), then `MeetingScheduler.completeBooking` so the day's booking leaves `scheduled_meetings` the way the Today agenda clears a started meeting; `schedule_meeting` → `MeetingScheduler.bookMeeting`, the meetings tab's date-picker path (one individual booking per student — another day moves it), refusing days `SchoolCalendarService` says school is out; `add_follow_up` → `NewTodoForm.createTodo`; `assign_work` → `WorkAssignmentService.create`, the Quick New Work sheet's own path (2026-11-21); `update_work` → `WorkLogService.log` (status, per child, settling the row's check-ins; `complete_check_in_on` as a "seen, unchanged" log) / `WorkLogService.finishPart` (`completed_by`); `mark_mastered` → `MasteryMarking`, the Checklist's and the presentation sheet's path; **`mark_attendance` → `CDAttendanceStore`**, the chokepoint that enforces `ClassroomPermissions`, stamps attribution, and assigns the record to the right store — never write `CDAttendanceRecord` directly; `schedule_presentation` → `PresentationFactory.makeDraft` + `schedule(onDay:)`, reusing an existing unpresented plan for the same lesson and exact student set, and promoting each child's matching planned year-plan entry into it (`YearPlanPromotionService.promoteMatchingEntries`; since 2026-11-21 the entry moves to the plan's day, as on every screen); `reschedule_presentation` refuses a closed day as `schedule_presentation` does; `skip_year_plan_entries` and `clear_year_plan` → `StudentDeparturePlans.plannedEntries` + `skip`, the same call the roster editor and the school-year rollover make when a child departs (`clear_year_plan` scopes by track / before-date and previews first); `update_presentation_roster` → the presentation detail's Save shape (`studentIDs` in place + `modifiedAt`); `discard_presentation` → the planning list's context-menu delete, confirm-gated (no `confirm` = report only; `confirm: true` deletes in that call, no preview call required), and, like every in-app delete since 2026-09-29, it goes through `PresentationRecordCleanup.prepareToDelete` (history rows deleted, promoted year-plan entries back to `planned`).
- **A presentation's given rows and promoted entries follow it (2026-09-29).** `CDLessonPresentation` rows (what the year plan and the regive guard read as given) and `CDYearPlanEntry.promotedAssignmentID` hang off a presentation by id, so every path that deletes a presentation, un-marks it or takes a child off it calls `PresentationRecordCleanup` (`prepareToDelete` / `unmarkPresented` / `removeStudents`) before the change. A child released from another plan by `YearPlanReleaseService` keeps her entry, repointed at the presentation that answered it; Just Presented's Undo restores released plans from a `YearPlanReleasePreimage` (a discarded plan is recreated with its notes through `ManagedObjectSnapshot`). A corrected given date moves the rows' `presentedAt`.
- **Departure is a cascade, and it has two halves.** Withdrawing or transferring a child takes her off lessons planned but not yet given (`CDLessonAssignment`, which would otherwise generate work naming her) *and* marks her still-`planned` `CDYearPlanEntry` rows `skipped` (they would otherwise go on accruing "behind pace" forever). Both live in `StudentDeparturePlans`. Since 2026-11-21 status and last day are written together in one place, `StudentRepository.updateEnrollment`, which runs the whole cascade (`StudentDeparture.carryOut`: also the schedule's groups and her own open work, everything only after her last day); the student page offers it, `update_student` always runs it, and `RolloverService.apply` still writes its outcomes itself and retracts the plans and entries alone. Entries are **skipped, never deleted**, so a girl who re-enrols finds her plan intact. Her promoted entries follow the assignment she comes off: `retract` marks them `skipped` too, and an assignment it deletes sends anyone else's entries promoted into it back to `planned`. Scheduling a lesson lays no entries on the rest of its sequence (since 2026-11-03; it used to, three school days apart), so nothing re-grows what the cascade retired.
- **Two deliberate boundaries** in an otherwise total surface: nothing deletes a record outright — the two exceptions are `remove_student_from_work`, which is two-step (a call without `confirm: true` only reports the plan) and goes through `WorkDeletionService`, so removing an owner promotes a remaining participant rather than deleting a shared row, and `discard_presentation`, gated on the same `confirm` flag (a first call with `confirm: true` deletes at once) and refused for anything already given — and nothing sends anything to families. Guardian emails and meeting notes *are* exposed; that was an explicit decision, not an oversight.
- Where the model has columns the app never adopted, tools follow the app: `CDSupply.minimumThreshold` / `unit` / `isOnOrder` exist in the `.xcdatamodel` but no Swift property declares them and nothing writes them, so `list_supplies` offers a caller-supplied `below` instead of a reorder threshold. **Check the Swift entity class, not the model** — `TransitionPlan`, `PrepChecklist`, `Initiative` and `WorkCycleSession` have no Swift class and no app code at all, so there is nothing to expose; `DevelopmentSnapshot` has a class but nothing writes it.
- **Model `representedClassName` often differs from the Swift class**: `Schedule` → `CDSchedule`, `ScheduleSlot` → `CDScheduleSlot`, `CommunityTopic` → `CDCommunityTopicEntity`. Grep for `class CD<Name>` before writing a fetch.
- **App-level services reach MCP through `MCPAppServices`**, a one-slot locator `AppServicesLauncher` fills with `AppDependencies` just before the server starts; `makeTools(context:dependencies:)` passes a provider to the tools that need it. `create_backup` → `AutoBackupManager.performManualBackup` (the `.manual` trigger: never change-gated, ignores the auto-backup switch, always writes a file); Under tests the provider returns nil (the tools say the app is still starting) or a container on the in-memory stack. `sync_status` needs none of this because `CloudKitSyncStatusService` is a singleton.
- **School calendar (2026-09-18):** `school_calendar` / `set_school_days` / `update_school_calendar`. Days are written through `SchoolCalendarService.setSchoolDay`, the explicit, idempotent form of the Settings grid's `toggleNonSchoolDay` (weekday out → `NonSchoolDay` with `reason`; weekend in → `SchoolDayOverride`, any `NonSchoolDay` on it removed because it would win under `SchoolDayChecker`), so every school-day cache drops the same way; the year settings (start month/day, counter epoch) go through `AppDependencies.schoolYearStore`, the object the Settings pickers bind to, and so need the `MCPAppServices` provider.
- **Two gotchas when adding a tool.** Inside an `inputSchema` dictionary literal a concatenated string needs an explicit `.string("…" + "…")`, but the tool-level `description:` is a plain Swift `String` and must not be wrapped. And keep each file under SwiftLint's 400-line limit by splitting reads from writes (`+Work` / `+WorkWrites`), not by growing one file.
- Keep the MCP and on-device (`NotebookTools`) toolsets' semantics aligned when changing either. The meeting/follow-up tools are aligned by construction: their chat counterparts (`Services/AI/NotebookTools+Meetings.swift`) are thin bridges onto the same `MCPNotebookTools` handlers; chat has no per-call approval UI, so those chat write tools' descriptions restrict them to explicit guide requests.
- Teaching-album tools: `albums` views `search` and `page` (MCP) go through `Albums/Search/AlbumCorpusLookup.swift`. Album pages have no UUID, so they cite `[albumPage album="<file>" page=<n>]` instead of `[kind id=<uuid>]` and don't feed the evidence collector.

## Rules (moved from CLAUDE.md, 2026-10-04)

Moved verbatim from `Cosmic Daybook/CLAUDE.md` on 2026-10-04 so that file keeps only a pointer and the few rules a session needs before touching this area. These are still rules: follow them.

A macOS-only server in `Services/MCPServer/` on `127.0.0.1:43117` (token preamble), bridged to Claude Desktop by `Scripts/mcp/cosmic-daybook-mcp`, toggled in Settings → AI Features → Claude Desktop. The design, the tool table and the detailed working notes are in `docs/Technical notes/MCP_SERVER.md`. When adding or changing a tool:

- **Every write goes through the service the in-app control uses**, never straight to Core Data.
- Give every tool an `MCPToolAnnotations`, and add non-read-only and destructive names to the literal sets in `MCPToolRegistryTests` (which also pins the tool count). Only a tool whose effect leaves the Mac is open-world (`send_attendance_to_school`); add it to the test's open-world set and say why here.
- A confirm-gated preview or "nothing changed" return calls `MCPCallOutcome.markNothingWritten()`. A write that can refuse after applying part of its input runs inside `undoingOnFailure(context)`; never call `rollback()` on the view context. Scopes don't nest: a tool whose service runs its own `ContextMutationTransaction` isn't wrapped again. Check every save result.
- **Design limit, the shared view context:** a successful MCP write's save also saves the guide's other unsaved edits in the view context, and an invalid unfinished edit of hers (a form left half filled) makes every MCP write fail with "could not be saved" until she finishes or discards it. It follows from the rule above: writes go through the in-app services, which work on the view context.
- Batches resolve every name before writing and land in one save; history reads take `since` / `until` through `DayWindow`.
- Nothing deletes outright except the three confirm-gated tools (`remove_student_from_work`, `discard_presentation`, `remove_lesson_attachment`); `send_attendance_to_school` is the one tool that sends anything outside the notebook.
- Deleting, un-marking or taking a child off a presentation calls `PresentationRecordCleanup` first; departures go through `StudentRepository.updateEnrollment` (the cascade is `StudentDeparture`, built on `StudentDeparturePlans`).
- **Check the Swift entity class, not the model:** `representedClassName` often differs (`Schedule` → `CDSchedule`, `CommunityTopic` → `CDCommunityTopicEntity`). Grep `class CD<Name>` before writing a fetch.
- App-level services reach tools through `MCPAppServices`.
- Split reads from writes (`+Work` / `+WorkWrites`) to stay under 400 lines. Inside an `inputSchema` literal a concatenated string needs `.string("…" + "…")`; a tool's `description:` is a plain `String`.
