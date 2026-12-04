# Jewish school add-on

> **Working on it.**
> In short: everything Jewish in Cosmic Daybook sits behind one synced "Jewish school" add-on switch, and Danny's own Montessori lessons get linked to the parshiyot and chagim ("Through a Jewish lens"), with adapted lessons, a This week card and sheet on Today, a Parsha year map, and Claude tools to read and set the links.

Approved by Danny 2026-12-03 ("love it", then "Yes, build it after the library"). Mockups: https://claude.ai/artifact/NJP3qxUARV365ZwhoFGMev (proposal, Settings › Add-ons, Today, This week sheet, an album lesson through a Jewish lens, Parsha year map). Branch `judaic-addon`, begun off the pushed `library-essentials` (cd5ab0f5c, schema 26 / backup 48) and rebased onto main ac0dc002b on 2026-12-04 at Danny's go-ahead.

## Rules for this build

- No schema change. Schema 26's `ParshaConnection` (lesson, key, kind "parsha"/"chag", note, createdAt) is the only new storage used. If something needs a field, it is reported, not added.
- No merge, no TestFlight, no writes to the live notebook. Debug builds open the real notebook, so screens are checked with the Sample Class, in-memory stores and pictures drawn from the real views in tests.
- Core stays plain Montessori. The timetable engine and Up next's "away" warnings are core and work the same with the add-on off. The Kodesh teacher's schedule became part of the add-on on 2026-12-04 (section 10).
- Look for a cut (standing rule): the cut here is step 8.

## Design

### 1. The add-on switch

- Stored in iCloud key-value settings through `SyncedPreferencesStore` (the same store as the attendance email and Up next settings), so Danny's Mac and iPad agree. Keys: `JudaicAddOn.enabled` and one per part: `JudaicAddOn.hebrewDate`, `.thisWeek`, `.hebrewBirthdays`, `.lessonLinks`, `.kodesh`, plus `JudaicAddOn.kodeshLaneID` (section 10). No new entity.
- Nothing is written until Danny flips a switch. While the main key is unset, the add-on counts as on when the open notebook has Hebrew data (any parsha connection, any lesson with a `parshaKey`, or any child marked born after sunset), and off otherwise. So Danny's notebook keeps everything, and a fresh notebook starts plain. A sub-switch that is unset counts as on.
- The Daybook Assistant reads the same key-value store (its entitlement names the notebook's store). On Danny's own iCloud it follows his switch; on an assistant's own iCloud the key is absent and the Hebrew date line stays, as today.
- Settings gets an "Add-ons" category (Your classroom) with the Jewish school switch and its five sub-switches. Off hides; nothing is deleted.

### 2. What the switch hides

Hebrew date and parsha: the Schedules header (`HebrewDateText`), its week line, the Assistant's Schedule header, the Calendar's Saturday parsha labels. Hebrew birthdays: the roster column, Class Glance's Hebrew birthday rows, the child's About row, the born-after-sunset switch (add and edit), and the `list_students` line. Lessons through a Jewish lens: the lesson page section, strand-row marks, adapted marks. This week: the Today card and sheet, and the year map.

### 3. Through a Jewish lens (lesson page)

A fold on the lesson page lists the lesson's connections (parsha or chag name, when it comes round, the how-to note) with Add, Edit and Remove. The picker lists the 54 parshiyot (`HebrewParshaService`) and a fixed list of chagim (`ChagCalendar`: rosh-hashanah, yom-kippur, sukkot, simchat-torah, chanukah, tu-bishvat, purim, pesach, lag-baomer, shavuot, tisha-bav; dates from Foundation's Hebrew calendar). `ParshaConnectionService` is the one writer. A strand row shows a small mark with the first linked parsha or chag.

### 4. Adapted lessons

No new field: an adapted lesson is a Personal lesson of kind Adaptation (`sourceRaw`, `personalKindRaw`, both existing) whose `derivedFromLessonID` names the album lesson it builds on, filed in the same strand right after it. The lens section's "New adapted lesson…" makes one. Rows and the page say "Adapted" (and "Jewish lens" when it has connections).

### 5. This week

A compact card on Today (parsha, the coming chag, how many of Danny's lessons connect, a Hebrew birthday soon) opens the This week sheet: parsha name in English and Hebrew, passage, topics, "Your lessons that connect" with Plan (the normal planning sheet: an Inbox plan for the children chosen, so no child's turn is jumped) and Pages (the lesson page), Coming up (chagim, Rosh Chodesh), Hebrew birthdays, and ‹ › week stepping. It replaces the This Week's Parsha sidebar row: `thisWeeksParsha` and `parshaCalendar` become aliases to Today, landing on the sheet.

### 6. Parsha year map

From the sheet: the Hebrew year's Shabbatot down (date and parsha; chagim as rows of their own), Danny's areas across, each cell the lessons linked to that week, marked Given that week / Planned / Not planned in words as well as color, this week highlighted, and Print through `PDFPrinting`.

### 7. Claude

One new tool, `parsha_week` (read: a week's parsha, passage, topics, the lessons linked to it or to a chag that week with where each stands, what's coming up and Hebrew birthdays; or, with `lesson`, one lesson's links). The write rides on `update_lesson` (`parsha_link`, `parsha_note`, `parsha_unlink`), which already edits a lesson in place, through `ParshaConnectionService`. Built this way rather than as a second tool (`set_parsha_connection`) to keep the tool count down: 66, not 67.

### 8. Retire

`ThisWeeksParshaView`, `ParshaCalendarView`, `ParshaSuggestionService` with its UserDefaults cache and the in-app suggestion screen, `ParshaLessonEditorSheet`, `ScheduleParshaLessonSheet`, `TagLessonToParshaSheet`. Kept: `HebrewParshaService`, `SpecialShabbatService`, the metadata JSON, `HebrewDateText`, `HebrewBirthday`, the `parshaKey` column, the Parsha exception in the duplicate-name rule and the days-since-last-lesson Parsha skip (later clean-up, Danny's call).

### 9. Sample Class

A few connections and one adapted lesson, so the screens show something. Morah Rivka, who teaches the Sample Class's Kodesh blocks, is its Kodesh teacher.

### 10. The Kodesh teacher's schedule (added 2026-12-04)

Danny: "The judaic add-on is where the kodesh teacher's schedule should be." No new data: her lane, blocks and groups stay Schedules' own (`CDTimetableLane`, `CDTimetableBlock`), edited in Schedules' editor.

- A fifth part, "Kodesh teacher's schedule", and a picker in Settings › Add-ons for which Schedules person lane is hers (`JudaicAddOn.kodeshLaneID`, synced). Unpicked, it is the person who teaches blocks named Kodesh, else a person lane named Devora (`KodeshTeacher`). A button opens Schedules to edit her blocks.
- The This week sheet gets a "Kodesh with <name>" section: each school day, her groups with their times and children (from `ScheduleDayResolver`, so one-day changes count), who is out, and a note when she is out (`KodeshWeek`).
- With the add-on or this part off, her lane leaves the Schedules page (columns, pickers and week view; `SchedulesPageModel.hiddenLaneIDs`). Her data stays, and the day is still worked out with her in it, so Up next's "away" warnings and the guide's lesson clashes are the same either way.
- The Daybook Assistant's Schedule tab leaves her lane off the same way (`KodeshLaneRule`, shared with the notebook's `KodeshTeacher`), reading the add-on's iCloud key-value settings. On an assistant's own iCloud nothing is stored, so there she stays, as the Hebrew date line does (Danny's call, 2026-12-04: no change).

## Progress

- [x] 1. Add-on switch
- [x] 2. Gating
- [x] 3. Through a Jewish lens
- [x] 4. Adapted lessons
- [x] 5. This week
- [x] 6. Parsha year map
- [x] 7. Claude tools
- [x] 8. Retire
- [x] 9. Sample Class
- [x] 10. Kodesh teacher's schedule
- [ ] Builds, whole suites, pictures, report

## Results (2026-12-04)

- Builds: iPad simulator (Debug), Mac (Debug), Mac Release and the Daybook Assistant all build with no errors and no new warnings. (The slow type-check timing notes the Debug build prints are in older files and change with how busy the Mac is.)
- Tests: the suites this touches, 230 tests in 36 suites, pass. The whole notebook suite ran 5,345 tests in 871 suites with one failure: the pinned list of Settings categories didn't have Add-ons yet. That test is fixed and rerun. The Assistant suite (iPhone SE, iOS 26.5): 663 tests in 93 suites pass.
- New tests: `JewishSchoolAddOnTests` (the switch and its parts, synced keys, Hebrew-data default, header line, chag dates, links, adapted lessons, This week, the Claude tool, and the Kodesh teacher: found by her blocks or by name, her week, her lane hidden with the warnings unchanged) and `JewishSchoolPictureTests`.
- Pictures (light and dark, drawn from the real views over the Sample Class on Wednesday, December 17, 2025): `docs/Pictures/Jewish school add-on/` 1 Settings Add-ons, 2 Today This week card, 3 This week sheet, 4 Lesson Jewish lens, 5 Parsha year map, 6 This week Kodesh. The picture renderer can't draw system switches and pickers, so in picture 1 they show as yellow placeholder boxes; the words around them are the real ones.
- Not in this build: the report's "Fill in holidays…" and a parsha note on giving records; the Parsha exception in the duplicate-name rule and the days-since-last-lesson Parsha skip stay for a later clean-up.

## Onto main (2026-12-04)

Danny chose "Yes, move it onto main". The four add-on commits were rebased onto main ac0dc002b (which has the essentials merge); nothing was merged into main.

- Clashes: Today's sheets kept both main's "Before you go" sweep sheets and the This week sheet (the sweep pair now sits in a helper of its own). Main's new roster replaced Class Glance and the table's Hebrew Birthday column, so main's side was kept there, and its own Hebrew birthday tags ("Hebrew birthday Tue" beside a name, in the list and the table) now follow the add-on's Hebrew birthdays part. Main changed `ScheduleParshaLessonSheet`, which the add-on retires; it stays retired.
- The two small calls: the Assistant's Schedule tab hides the Kodesh teacher's lane when that part is off; the assistant's Hebrew date line keeps following her own iCloud.
- Tests: `JewishSchoolKodeshTests` (split out of `JewishSchoolAddOnTests`) adds the Assistant's rule.

## Answered questions

1. The Assistant's Schedule tab hides the Kodesh lane when that part is off: done.
2. The assistant's Hebrew date line follows her own iCloud: kept.
3. Onto main: done (above).
