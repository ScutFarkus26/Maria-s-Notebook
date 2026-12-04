# Assistant audit fixes (items 1–9)

> **Working on it.**
> In short: Nine fixes from the Daybook Assistant audit of 2026-12-04 (sends that never reach ParentLocker, one big button, a 10-second Undo, real buttons, a school-day override, frosted notices, wording, tests by feature, and Settings), on branch `assistant-fixes-1-5`, not merged.

From the audit report of 2026-12-04 (https://claude.ai/artifact/1Nsv8VMB5w7SvqfUa3hDjh). Danny asked for items 1–5 ("do 1-5"), then 6–9. Built on branch `assistant-fixes-1-5` from main `d6251e662`. Not merged to main and not uploaded to TestFlight.

## What changed

1. **A send that never reaches ParentLocker.** While this iPhone owes a send for today (Close Arrival & Send, Send Now, a retry, or changes made here after the day went), a notification is set up for five minutes later: "Attendance hasn't reached ParentLocker yet. Open Daybook Assistant to send it." It is set up once per stretch of owing, never asks for permission, and goes away when the send lands or nothing is owed (`ParentLockerNudge`, followed from `ParentLockerSync.owesSendToday`). It isn't shown while the app is open. When a new day drops a send still owed, at midnight or at the first launch after, the sync says which day (`ParentLockerSync.onUnsentDayDropped`), and the next morning the ParentLocker row shows "Yesterday's attendance never reached ParentLocker." (or "Some of yesterday's changes…") with **Send Yesterday's** and a close button. The line stays up to a week, and only while that day still reads as not sent (the guide's backstop may have sent it overnight). Days go by the classroom's calendar (`AppCalendar`). A View-only phone gets no line.
2. **One big button.** Whatever comes next (Close Arrival & Send, Close Arrival & Email, Email the Front Desk, Send to ParentLocker, Sign In, Send Again, Send an Update) is one full-width prominent button at least 44 points tall (`AssistantPrimaryButton`). Close Arrival still asks first. While the Undo line holds the bar, a row's own button shrinks back to the old small one, so the bar never shows two big buttons.
3. **10-second Undo.** Close Arrival's Undo window is 10 s (was 6 s), in both apps (`ParentLockerSync.closeArrivalUndoWindow`); the send still goes 11 s after closing, far inside the guide's 60 s backstop. With ParentLocker the bar counts down "Sending to ParentLocker in 9…" beside a 44-point Undo button, and VoiceOver hears the countdown once. Email keeps "Marked 3 absent · Undo". In the notebook the toast's Undo waits for the longer of 10 s and the toast.
4. **Real buttons.** Not signed in, a send that didn't go, and children who need a look each get a button (Sign In to ParentLocker, Send Again, "2 children need a look" opening the list). Lines that open a menu carry a chevron. The bar keeps its height: the button replaces the line's old link, it isn't added beside it.
5. **"School Is in Session Today".** On a day the guide's calendar calls no school, the day-off screen offers this button (today only, not on a View-only phone or a locked day). It asks first. The notebook has no shared override to reuse (its override is per mark), so this is **a note on this iPhone only** (`AssistantSchoolInSession`): the class shows, marks save and sync, and ParentLocker sends as usual, but the guide's calendar doesn't change and other phones still show no school. A notice says "School is in session today on this iPhone."
6. **Frosted day notices.** The locked-day, school-in-session and error notices sit on the same frosted capsule as the count line.
7. **Wording.** "Here" for Present in the Assistant (the notebook keeps Present); "Pickup time" for early pickups ("Set Pickup Time…", "Pickup time reminder"); "children", not "students"; "the class's regular supplies"; and the slips from the audit ("The tile shows when; mark Left Early when they go.", "Checking whether it's already been sent…", "With Danny", "Tap when something runs low. Hold to change it back.").
8. **Tests by feature.** The fix-round test files were moved into feature-named files and the shared helpers into `Daybook Assistant Tests/Support/`, with no change to any test. Its own commit; the counts before and after are in Progress.
9. **Settings.** The Classroom sheet is now Settings, behind a gear, in this order: Your name, ParentLocker, Reminders, Look (name order, Group by Level, background, bells), Help (tile key, share the app's log, class code), then Leave. Every footer is one line, and every tab's button has the same accessibility hint.

## Check on a device

Try the countdown, the big button, the stuck-send reminder and Settings on the assistant's SE once these fixes are in a build: [the row in Tide](tide://box/Areas/App%20Development/Daybook%20Assistant/To%20do.md?text=Once%20the%20Assistant%20audit%20fixes%20are%20in%20a%20build%2C%20try%20the%20countdown%2C%20the%20big%20button%2C%20the%20stuck-send%20reminder%20and%20Settings%20on%20my%20assistant%27s%20SE).

## Expected conflicts

Checked 2026-12-04 with `git fetch`: today-one-list, lessons-, library- and students-essentials and up-next-line are all already in this branch's base (`d6251e662`). Since then main has changed only `docs/Start here.md` (`ac0dc002b`), so that index is the one file expected to conflict: keep main's version and run `docs-index` again. A branch begun later that touches the Assistant's bottom bar (`AssistantArrivalBar*`, `AssistantFrontDeskRow`, `AssistantParentLockerRow`), the Settings sheet (`AssistantClassroomSheet*`) or the Assistant's test files (renamed by item 8) would meet these changes.

## Progress

- [x] Item 8: regroup commit 455fdab7f, its own commit. The Assistant suite ran 663 tests before and 663 after (93 suites before, 98 after, from structs split into their own files), all passing.
- [x] Items 1–7 and 9, with tests in feature-named files (ParentLockerNudgeTests, AssistantBottomBarTests, AssistantSchoolInSessionTests, AssistantSettingsAndWordingTests; the notebook's ParentLockerUnsentDayTests). Three older checks updated to the new words (Here, With Danny).
- [x] Both apps build with no new warnings. Daybook Assistant suite: 689 tests in 102 suites, all passing (iPhone SE, iOS 26.5). Notebook attendance and ParentLocker suites: 529 tests in 72 suites, all passing (iPhone 17).
- [x] Pushed to origin assistant-fixes-1-5, not merged.
