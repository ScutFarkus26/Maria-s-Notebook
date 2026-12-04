# Jewish school add-on

> **Working on it.**
> In short: everything Jewish in Cosmic Daybook sits behind one synced "Jewish school" add-on switch, and Danny's own Montessori lessons get linked to the parshiyot and chagim ("Through a Jewish lens"), with adapted lessons, a This week card and sheet on Today, a Parsha year map, and Claude tools to read and set the links.

Approved by Danny 2026-12-03 ("love it", then "Yes, build it after the library"). Mockups: https://claude.ai/artifact/NJP3qxUARV365ZwhoFGMev (proposal, Settings › Add-ons, Today, This week sheet, an album lesson through a Jewish lens, Parsha year map). Branch `judaic-addon`, off the pushed `library-essentials` (cd5ab0f5c, schema 26 / backup 48).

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
- Not done: the Assistant's Schedule tab still shows her lane (it reads the share and has no add-on settings screen); open question for Danny.

## Progress

- [ ] 1. Add-on switch
- [ ] 2. Gating
- [ ] 3. Through a Jewish lens
- [ ] 4. Adapted lessons
- [ ] 5. This week
- [ ] 6. Parsha year map
- [ ] 7. Claude tools
- [ ] 8. Retire
- [ ] 9. Sample Class
- [ ] Builds, whole suites, pictures, report
