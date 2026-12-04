# Students essentials

> **Done 2026-12-04** (d6251e662). Merged to main with the library and lessons work; not yet seen running on a device.
> In short: The Students roster and the child's page cut down to what Danny uses every day: six roster columns, one header, three tabs (Overview, Learning, Notes), and about 4,900 fewer lines of app code.

Danny approved this on 2026-12-03 from a plain-English report and three mockups (roster, child Overview, child Learning). No Core Data model change, no backup format change, no TestFlight.

## What changed

### Roster
- **Six columns on the Mac:** Child (picture, name, "Upper · 2nd year"), Today (Here / Absent / Late 9:20, always in words), Last lesson (with "Area · 7 days ago"), Up next (with "Area · Thu"), Observed and Work ("2 open").
- **⚠ means overdue:** no lesson in 5+ school days, or no observation of the child in 3+ weeks. It always shows the sign and darker orange text, never color alone. Whole-class lesson notes don't count as observations.
- **Filter:** All / Upper / Adolescent, with counts. The Lower filter is gone; any Lower child shows under All.
- **Former students** are now one link at the bottom: "Former students (16)".
- **On iPhone and iPad** each row shows the same facts in two lines.
- **Search** now matches nicknames.
- **Loading:** every column loads for the whole class at once.
- **Saved order:** the repair for the hand-set order moved out of the view into the view model.
- **Taken out:** the class glance panel, the scope chips, "Birthdays This Week", and the hidden Age and Birthday columns.

### The child's page
- **One header:** the shared picture, full name, "Upper Elementary · 2nd year · age 10 · Here today", and three buttons: Log observation, Give a lesson and Edit. A "…" menu holds Start Meeting and Documents. Delete is now inside Edit. Plan Lessons and its AI planning views are gone.
- **Three tabs: Overview, Learning, Notes.** Notes has Observations, Meetings and Characteristics in one row at the top. Every meeting feature is kept. A saved tab from before opens on the matching new one.
- **Overview, top to bottom:**
  - Last lesson and Up next cards (Up next has Not ready).
  - Last lesson in each area, with overdue areas flagged.
  - Working on and Watching.
  - The latest observation of this child, with "N class notes since".
  - Attendance this month.
  - A closed "About" section: birthday, Hebrew birthday, guardians and level history.
  - Empty rows are hidden.
- **Year in the cycle** (1st, 2nd or 3rd year) comes from the birthday-based grade the app already worked out. Upper: grade 4 is 1st year, 5 is 2nd, 6 is 3rd. Adolescent: 7, 8 and 9. With no birthday, or a grade outside the level's band, only the level shows. It replaces the Florida grade row.
- **Learning** replaces Progress, History, the student's Year Plan tab, the Three-Year View and Past Learning:
  - Strands are grouped by area, with step squares: mastered, given and practicing, up next, not yet. Each state differs in fill and border, and there is a legend and a spoken label.
  - A "Next: …" line under each strand.
  - Recent lessons, with All past lessons.
  - A This year / All 3 years toggle.
  - Step states come from the Class Grid's existing rules.
  - A strand last given in an earlier school year is never marked overdue.
  - Tapping a strand opens the existing strand sheet, where lessons are marked.
- **The year plan** is still edited from a Year Plan button on the Learning tab, which opens the old editor in a sheet. It is the only way in now.
- **Add Student and Edit** use one grouped form. The Add sheet sizes itself, and new children start at Upper.
- **Loading:** the page loads only this child's lessons, not every one in the notebook. The Files tab reads its documents once.

### Fixes underneath
- **Claude's name lookup** prefers children in the class, then former children, then sound-alikes. A former child is still reached by id or full name. A partial or sound-alike name now gets "Did you mean Sarah K?" instead of being picked silently, because these tools write records.
- **One Up next rule** (`StudentUpNext`): the Up next line's pick, else the earliest planned lesson. The roster, the Overview, the Learning tab and Claude's `student_record` all use it.
- **Deleting a child** also takes them off timetable blocks, changes and bookings.
- **Spotlight** and Today's follow-ups use "has left", so a child leaving Friday is still found until then.
- **One spelling per level** (`Level.title`, `Level.shortTitle`). "Promoted …" and level history come from LevelChange.
- **`student_record`** with no `sections` returns the essentials: profile, recent lessons, up next, work, observations and attendance.

### Taken out (Danny approved)
- **AI Insights and Parent Summary.** The DevelopmentSnapshot entity stays.
- **Test-student hiding.** Every student now shows everywhere. That includes the two names it used to hide, "Danny De Berry" and "Lil Dan D", if they exist in the notebook. The two old preference keys stay because settings backups list them.
- **The Find Students sheet.** The main student picker stays.
- **CSV student import**, including the File menu's Import Students (⇧⌘I).
- **Dead code:** the `nextLessons` helpers (the stored column and its backup line stay) and the unused ParentCommunication helpers. TransitionPlan and the old track entities had no code left to remove.

### Size
- App code (notebook and Assistant): 5,034 lines added, 9,941 removed, so about 4,900 fewer.
- Tests: about 800 more lines, mostly new tests.

## Checks
- **Builds:** iPhone simulator, Daybook Assistant, Mac Debug and Mac Release all build with no warnings.
- **Tests:** the whole notebook suite passed: 5,181 tests in 853 suites, on one iPhone simulator. The Daybook Assistant's suite passed too: 663 tests in 93 suites. Before the work, the notebook suite was 5,179 tests, all passing.
- **Pictures:** drawn from the real views with `ImageRenderer` in a simulator test on sample data, not captured from the running app. They cover the roster (Mac columns and iPhone rows), the child Overview and the Learning tab (wide and phone), each in light and dark mode. The segmented controls and the "…" menu show as placeholders, because the renderer can't draw them.
  - [Roster on the Mac](<../Pictures/Students essentials/Roster - Mac columns - light.png>), [roster on iPhone](<../Pictures/Students essentials/Roster - iPhone rows - light.png>)
  - [Child Overview, wide](<../Pictures/Students essentials/child-page-wide-light.png>), [on iPhone](<../Pictures/Students essentials/child-page-phone-light.png>)
  - [Learning, wide](<../Pictures/Students essentials/learning-wide-this-year-light.png>), [on iPhone](<../Pictures/Students essentials/learning-phone-this-year-light.png>)

## Not checked on screen
None of this has been seen running. The real Mac table and its sorting, the segmented filter, the "…" menu, Not ready, Edit › Delete, the sizing of the Add and Edit sheets, and the Year Plan sheet were never shown. Click through the new Students screens after merging and installing: [Tide row](tide://box/Areas/App%20Development/Cosmic%20Daybook/To%20do.md?text=After%20the%20students-essentials%20branch%20is%20merged%20and%20installed%2C%20click%20through%20the%20new%20Students%20screens%20on%20the%20Mac%20and%20iPhone).

## Choices made along the way
- "Upper Elementary · 2nd year": the level keeps its single spelling, with a capital E.
- About shows "Add Parent or Guardian" even when there are none, because it's the only place to add the first one.
- On the Learning tab, the toggle picks which strands show and never changes a square. "Watching" means the lesson has an open follow-up.
- The roster's overdue rule is 5 school days; Today's own "needs a lesson" count is still 7.
- Removed and not replaced: the per-child follow-up list (open reports still show under Working on), Great Lessons and the recall ring on the child's page (still in the Class Grid), and the untouched-days setting.
- On a Learning row, "Next" is the first lesson not yet given. The strand sheet instead marks a planned lesson "Planned" and the one after it "Next", so the two can name different lessons, and a row can show an Up next square before a given one when lessons were given out of order.
- Not ready on the Overview card uses the same action as Today's Up next card. It is not offered in the Sample Class.
- Left for later: `FollowingPresentationsView`'s `.student` style and the AI lesson-planning services (`Planning/AIPlanning/`, still read by Settings) are now unused. The manuals may still describe the old tabs and the removed screens.
