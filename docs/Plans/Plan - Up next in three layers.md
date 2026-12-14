# Up next in three layers

> **Done 2026-12-14** (43a298379).
> In short: Settings › Up next becomes one page in four parts (The basics, More rules, Special cases, and an AI assistant part only while the connector is on); Exceptions grow into special cases with five new kinds, ends that come on their own, a check-in, and assistant suggestions; three lead rules become built in.

Built on branch `up-next-layers` off the local branch `meetings-at-times` (9b4c1e3b2, not pushed), 2026-12-14. Later commits on `meetings-at-times` are merged in during the shared pass, which also runs the full suite, both platform builds and TestFlight. No schema change, no backup-format change.

Design: plan doc https://claude.ai/artifact/83jRGV67smMut134T8Xq2i, mockups https://claude.ai/artifact/Tq1NRGsXPTjbh4Kbu4cJpq (boards Main, Tweak, Mini, Blocks, Ends).

## Danny's decisions (2026-12-13)

1. Built for any Montessori teacher and fully usable with no AI. An assistant connected through the app's MCP connector is an add-on that uses the same building blocks; it never runs its own code.
2. Assistant suggestions wait for a tap in the app (Add it / No thanks), or a yes in the chat (`teacher_confirmed`).
3. Special cases end on their own when the app can see the goal is met (caught up, lesson given, mastered, practice caught up, work finished, back in school) or on a date. The rest stay until turned off, with a "Still need these?" check-in on Today's Wrap-up every 6 weeks (editable, can be turned off).
4. Keep a strand moving, Variety and No strand waits more than (2 weeks) become built in, with no switch.
5. Adolescents is shown as "A group with its own time" (internal names unchanged).

## Steps

1. **Plan** (this file). Commit it.
2. **Model and storage.** `UpNextException` grows: kinds `moveUp`, `moveDown`, `onlyIn`, `notOn`, `atMostPerWeek`; optional fields `weekdays`, `perWeek`, `endsWhen` (+ `lessonID`, `workID`), `endedReason`, `addedAt`, `keptOn`. Every new field is a Swift `Optional`, so entries saved before read as before (a test decodes today's JSON). Who added it reuses `fromNote` (true = the assistant). Suggestions, ideas and pending rule proposals are kept under their own record-only Up next mark keys (`UpNext.suggestedExceptions`, `UpNext.ideas`, `UpNext.proposals`), never in `UpNext.exceptions`, so an older build never plans with a suggestion. The assistant's permission is one synced key (`UpNext.assistantPermission`); the Mac mirrors "Allow Claude Desktop Access" to a synced key (`UpNext.assistantConnected`) so the iPad knows the assistant is on.
3. **Built-in rules.** `isOn` is always true for Longest, Keep a strand moving and Variety; the strand wait limit always holds (`strandLimitOn` removed; `strandLimitWeeks` kept, standard 2). Saved settings that turned them off are ignored. The encoder still writes `strandLimitOn: true` and leaves the built-ins out of `leadRulesOff`, so an older build on another device plans the same day. Parity and standard tests are updated for the new standard plan, which now breaks ties by momentum and variety and lets no strand wait past 2 weeks; unrelated tests are untouched.
4. **Planner.** `UpNextException.apply` feeds the new kinds into `UpNextInput`; the planner honors them:
   - move up / move down: a rank tier in `leads` before How it plans' order (the child-limit safety still comes first); with a subject, `choose` prefers (up) or puts last (down) that subject's lessons.
   - only in / not on: lessons in the subject are offered only on the allowed weekdays; a half-day limit reaches the timing rule (`UpNextTimingDays.withRules`), which treats the other half as busy for that child's lessons in that subject.
   - at most N a week: no more lessons in the subject once she has N in the calendar week (given, planned or picked).
   - Special cases bind only Up next's own picks, never Danny's own planned lessons (`isTarget`), and never break the basics: fixed blocks, absences, group size and strand order hold, and two in a half day still asks.
   - Two that clash (same child and subject: move up vs move down, only in vs not on; same pair: keep with vs keep apart): the newer (`addedAt`) wins; the page says which.
   - The Why line names the special case that moved or placed a lesson (`UpNextPick.specialCaseID`).
5. **Ends.** A special case ends on a date, on one day, every week (stays), or on its own when `endsWhen` is met. The check runs where `letGoOfOldExceptions` runs (the loader's daily pass), never in the planner or a view. It is deterministic on every device: `endedOn` is the day the data shows the goal met, `endedReason` a fixed sentence ("Ruth caught up Jan 6"). Ended ones keep Turn back on for 30 days. Ongoing ones with no end get "Still need these?" on Today's Wrap-up once 6 weeks (`checkInWeeks` in How it plans' settings, 0 = off) have passed since `keptOn`, else `addedAt`; an entry saved before this build has neither, and its clock starts the first time this build reads it (so the first Wrap-up doesn't list every old one).
6. **Settings page.** One Up next page: (1) The basics (day hours from Schedules, lesson length, largest group, one per half day, next lesson in album order, up to 3 strands at once as fixed text, subject mode chips); (2) More rules (plain sentences with switches and numbers, plus the Meetings section from `meetings-at-times`; built-ins named in one line); (3) Special cases (Exceptions renamed in the UI, new kinds in the builder, ends, Assistant tag, clash line); (4) AI assistant, only while the connector is on: connected state, one permission choice, suggestions with Add it / No thanks, pending rule proposals with OK / No, Ideas with a count and dismiss. Try it on Monday, What you changed, When should this start and Why lines keep working. iPad mini first, Mac Settings window, 44 pt targets, Garden look.
7. **MCP.** `up_next_exceptions` gains the new kinds, `ends_when` (+ `lesson_id`, `work_id`) and actions `suggest`, `add`, `end` (`off` kept as an alias), `on`, `remove`, `list` (author, state, ends, endedReason). `add` by the assistant saves only when the permission is Add special cases or higher, or the call passes `teacher_confirmed: true`; otherwise it saves a suggestion. New `up_next_settings`: `read` (basics and more rules in plain words), `propose` (a pending proposal the teacher OKs in the app; refused below "Also propose"), `idea` (adds an idea, counting repeats). Annotations, `MCPToolRegistryTests` line, tool count in the docs; the Manual if it lists the tools.
8. **Compile check and focused tests** (iOS only, `-only-testing` for the changed suites).
9. **Fable bug hunt** (planner and clashes, storage and back-compat, UI on iPad mini and Mac, MCP and permissions), fixes, compile check again.
10. **Push** `up-next-layers`. Not merged; the shared pass merges, tests and ships.

## Behavior changes

- Momentum and Variety now break ties in who goes first for everyone; no strand of a child's waits more than 2 weeks (the weeks number stays editable). A device on an older build keeps planning as before until it updates.
- `up_next_exceptions add` from the assistant now saves a suggestion unless the teacher allowed adds or said yes in the chat.

## Back-compatibility

- New kinds: an older build can't read them and keeps the entry untouched (`letGoOfOldExceptions` never deletes what it can't read).
- An older build that re-saves an existing kind (turning it off, say) drops the new optional fields (`endsWhen`, `addedAt`, …). It then reads as an ordinary every-week or until-date case; accepted.
- Settings: the retired switches are still written as on for older builds.

## Cut

- The switches for Keep a strand moving, Variety and No strand waits more than, and the code behind them (`strandLimitOn`).
- Nothing else is removed; the Ideas list is the place for wishes the blocks can't say, so no free-form rule is added.

## Also in this branch (for build 072)

- **Adolescents step, renamed only.** The step reads "A group with its own time". Its code stays in its own view (`UpNextOwnTimeGroupView`) because it moves to a "Merged classes" add-on later.
- **iPad crash on the sidebar button (build 071).** The class-and-year footer in the tab sidebar's bottom bar used `ViewThatFits`, and that hit a SwiftUI precondition while UIKit sized the sidebar. On iOS the footer is now always stacked; the Mac is unchanged. Own commit.
- **"Syncing from iCloud…" stayed over the tab bar.** Local saves kept restarting the import-finished timer. Now only a real import event (in the last 30 s) restarts it, and a finished import clears the note. Own commit, with a test.
- **Base compile fixes** on meetings-at-times: `MeetingDueBooking.Child` is Equatable, and MeetingSettingsView listens for `.syncedPreferencesDidChange`.

## Progress

- [x] 1 Plan
- [x] 2 Model and storage
- [x] 3 Built-in rules
- [x] 4 Planner
- [x] 5 Ends and check-in
- [x] 6 Settings page
- [x] 7 MCP
- [x] 8 Compile and focused tests
- [x] 9 Fable bug hunt and fixes
- [x] 10 Push

Merged with meetings-at-times f16e37c0b; full iOS suite run once (5,615 tests; the four failures fixed and re-run). Also fixed in the shared pass: a held meeting could land in time a special case says the child isn't available. Not done: checking the two iPad fixes on an iPad simulator (no simulator access at the time).
