# Plan - Lessons view A + Albums fold

> **Working on it.**
> In short: the Lessons library gets Danny's "Option A" polish, and the Albums section folds into it: an album is read in a lesson's Original album tab and searched from the Lessons search field.

Approved by Danny on 2026-12-11 ("ok, apply these changes"), from the mockups' boards MacA, iPadA, AlbumsMap, MacA2, MacA3 and iPadA2. Built on branch `lessons-albums-fold`. Only compile checks ran here; the shared merge, the full test suite and TestFlight are done by the "Make Up next a running list" thread.

## What changed

### Part 1: Lessons view polish
1. **Sidebar.** A long strand name wraps to a second line instead of being cut off. Counts stay grey (`LibrarySidebarView`).
2. **Strand list.** The header reads the title over "Area · N lessons". One segmented control (All / Not given / Given / No pages) replaces the Has pages / No pages yet / Planned chips (`LibraryFilterPicker`, `LibraryChip` now `notGiven`, `given`, `noPages`). The Planned filter is gone. The paperclip is gone: a small orange mark shows only on a lesson with no pages, and "had N" sits in a grey capsule on the right. The keyboard footer is gone; arrow keys, Space and drag still work.
3. **Lesson page.** The "Math › Squaring and Cubing › 1 of 39" line and "Before this" are gone. ‹ › are in the toolbar (⌘[ and ⌘] still work). The nickname is a quiet inline field, "Nickname", with the prompt "Add a nickname for the work list". It saves on Return or when the field loses focus. A "Practice" field for the practice line appears once there is a nickname or a practice line (`LessonNicknameField`; the old sheet was the only place to edit the practice line). The standing box is now one line, "Not given yet · not on Up next" or "Had by N · on Up next for …", with a prominent **Give…**. The "Not yet ready" count is dropped.
4. **Pages.** "Remade pages | Original album" is a segmented control on one row with the page count and Print. The pages fill the pane edge to edge with no grey frame. The Materials fold is gone.
5. **Floating + button.** The app-wide quick-capture button no longer shows over Lessons. New Lesson is in the toolbar's + menu.

### Part 2: Albums folded into Lessons
6. **Original album tab** (`AlbumPageReader`, new). It opens at the lesson's page, with ‹ ›, "p. N", a page-thumbnail toggle (PDFKit's own thumbnail strip) and, on iPad, a Pencil toggle. Ink saves 800 ms after a page's last stroke and flushes when the tab goes away or the app moves to the background, and existing ink shows. The reading position is saved after 1.5 s. The reader also took over the old Albums screen's hidden work: opening the library, renamed-album identity repair and picking up albums changed outside the app. A lesson with no remade pages but an album link opens on this tab. A lesson with neither shows a short empty state.
7. **Search.** The Lessons search field also searches album pages through `AlbumSearchEngine` (`LibraryAlbumSearch`). It shows "Lessons", then "In the albums" (album, page, lesson and snippet), with 8 results shown before "Show all". Scopes are Everywhere, This album (the open area's albums) and This strand (pages of the strand's own lessons). A page result opens the linked lesson on its Original album tab. If no lesson is linked, the page opens alone, labelled "Not a lesson in your library". The album library opens only when a search runs.
8. **Navigation.** The Albums row is gone from the sidebar and the tabs. `teachingAlbums` is now an alias of Lessons, and its raw value is kept. `AppRouter.navigateToAlbumPage`, Show in Album, the lesson's Album row, Handoff and the Today panel's "Open in Lessons" all open the lesson's Original album tab. Folder settings moved to **Settings › Intelligence › Albums** (`AlbumsSettingsView`): Choose or Add Albums Folder…, Remove, Keep All Albums in iCloud and Read the Albums Again.
9. **Removed UI.** The album shelf (`AlbumsLibraryView` with NewerCopy), `AlbumsSidebar`, `AlbumsRootView`, `AlbumsSearchView`, `AlbumDetailView` with its Ink, Sheets and ToolbarIDs files, `AlbumOutlineListView`, `PDFExportDocument`, Bookmarks, Notes and Highlights (`AlbumBookmarksAndNotesViews`, `AlbumPageNotesPanel`), `RelatedLessonsPanel`, `LinkedNotebookLessonsPanel`, `AlbumWindowHost` with its window scene, the Album menu (`AlbumsCommands`) and the Lessons side panel for album pages (`albumPagePanel`). Mac only: "Open Album in Preview" is in the lesson's … menu. No entity, schema or backup changed. Bookmarks, notes, highlights and recents stay in the store, and the MCP album tools keep the index and search.
10. **Book Club.** Nothing needed: the sidebar already drops an area with no live lessons (`LibraryModel.outline(of:)`).

## Cut or skipped
- **Add to Up next:** left out. Up next is worked out from each child's place in the strand, and no action puts one lesson on it. A comment in `LessonPageHeader` says so.
- **Use Newer Copy, per-album Keep in iCloud / Remove from iCloud, and Import Albums App Data…:** went with the album shelf. Settings keeps Keep All Albums in iCloud. The importer code and its tests stay.
- **Export Lesson as PDF:** not kept; Print and Open Album in Preview cover it.
- **Find in album, zoom and Go to Page:** gone with the reader; the Lessons search finds pages.
- **Handoff of an album page:** a device can still receive one, which opens Lessons, but the new tab doesn't offer one.
- **iPhone:** a page with no lesson opens nothing behind More, because the pushed layout has no column for it.
- **Kept only for other branches:** `AlbumsNavModel`, `AlbumsSidebarItem` and `AlbumFocusActions` still compile because `AlbumsAskView` and a test use them. The apple-27-guidelines branch deletes Ask, Summarize and `AlbumIntelligence`, which were left untouched here.

## Tests
These were edited to match but not run here: `LibraryModelTests` (the filter), `LibraryPictureTests` (the picker), `NavigationGroupTests` (14 rows, Library is Lessons only), the Handoff test in `ClassroomSwitchFix1017ReviewCShell` (an album page selects Lessons), `AlbumReadingPositionSaveTests` and `AlbumInkSaveTests` (now `AlbumReaderSaves`).

## Not checked on a device
Nothing here was looked at on screen: the layout on the iPad mini, the Pencil toggle and the search scopes all still need a look.
