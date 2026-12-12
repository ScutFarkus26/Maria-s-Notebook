# Apple 27 guidelines

> **Working on it.** Built on branch `apple-27-guidelines` (2026-12-11), compile-checked only; the Up next running list thread merges it, runs the full tests and both platform builds, and sends it to TestFlight.
> In short: fixes 1–9 from the iOS 27.3 / macOS 27.3 guidance report: text that follows Dynamic Type, one CloudKit event observer, the on-device Apple Intelligence features and Command Bar cut, concurrency tidied, labelled icon buttons, the 27 Document API, a safe iPad tab selection, and TipKit and old-build shims gone.

## Why

Danny asked on 2026-12-11 to apply fixes 1–9 of the report "Cosmic Daybook vs. Apple's iOS 27.3 and macOS 27.3 guidance" (claude.ai Doc Eyufu9hgozkPwGuT9LcYX2), as part of whittling the app down to its essentials. No user data changes and no CloudKit schema change.

## What changed

1. **Text sizes.** 151 fixed `.system(size:)` fonts became built-in text styles (the mapping `AppTheme.ScaledFont` uses; nothing below `.caption2`). Left fixed on purpose: large decorative icons, glyphs inside fixed circles and tiles, tiny grid cells, animation glyphs, and the Assistant's five (all icons in fixed frames or drawn symbols). **On the Mac this makes text smaller:** the text styles are 10 pt (caption, footnote), 11 pt (subheadline) and 12 pt (callout) there, so a 13–16 pt Mac label drops 2–4 points. That matches what `AppTheme.ScaledFont` already does across the app; if it reads too small, a macOS branch that keeps the old point sizes is the fix.
2. **Core Data stays.** No change.
3. **One CloudKit event observer.** `Services/Sync/CloudKitEventStream.swift` (both apps) observes `eventChangedNotification` once; 13 of the 16 observers read from it. Three stay, each with a comment: `CloudKitSyncStatusService+EarlyEvents` and `BackupService+RestoreAftercare` (tests inject a notification center), `ClassroomShareExportActivity` (records on CloudKit's queue).
4. **Cut: the on-device Apple Intelligence features and the Command Bar.** `CommandBar/` (with speech recognition), `Services/AI/`, the note editor's AI suggestions (Suggest Tags, Describe Photo), Quick Note's Fix Grammar / Professional Tone / Expand, observation summaries and reflections (and the Observations "Select" mode that fed them), the meeting summary generator and Meeting Insights, the student notes AI sheet and its notes formatter, album Ask and Summarize Lesson, and Settings' Apple Intelligence card. Settings › Intelligence is now **Connections** (Siri, Calendar, Tide, and Claude Desktop on the Mac); its raw value stays. The floating quick-note button's tap opens a new note. The speech-recognition usage key and `ENABLE_FOUNDATION_MODELS` are gone. Kept: the system Writing Tools button, Format Names, the "Show Today's Observations" intent, the album semantic index, and the now-unused `aiAllowAutomaticPrivateCloud` preference key (it is a backup row).
5. **Concurrency.** `nonisolated(unsafe)` 41 → 31, `MainActor.assumeIsolated` 56 → 50, `Task.detached` 23 → 15 (code lines, both apps). Awaited `Task.detached` blocks in the classroom share code became `@concurrent` functions; observer tokens became a Sendable subscription. The ones the pass changed or kept on purpose carry a comment. Left as they were, not reviewed in depth: about 30 `assumeIsolated` calls in observers already on the main queue, the album library's detached tasks, the Today's Observations intent's four `nonisolated(unsafe)`, YearPlanStaleness's cache and LessonAssignmentHistoryView's detached load.
6. **Icon-only buttons.** 57 got a plain-English `.accessibilityLabel`, and `.help` where they show on the Mac.
7. **API refresh.** The backup, PDF and diagnostics exports are `WritableDocument` classes; 40 text fields use `.bordered` with `.textInputBorderShape(.roundedRectangle)`; 12 alerts driven by a Bool over an optional use the item-based `.alert(_:item:)`.
8. **iPad tabs.** On a full-size iPad the tab view's selection is always a tab it shows (`RootAdaptiveTabs.visibleSidebarTab`), else the canonical page, else Today.
9. **Leftovers.** TipKit (`AppTips` and its uses), the restore path for builds before the current tab layout, and the privacy manifest's unused disk-space entry are gone.

Item 4 also took out what only those features used: the group note's mic and "Split by Child", Meeting Insights, the Observations Select mode, Today's "Capture…" menu item, and the test for R12 (it ran through the Command Bar's save).

## Not checked by eye

Compiled only (iOS app and tests, macOS app and tests, the Assistant and its tests); nobody has looked at the screens or run the tests yet: [Check the Apple 27 fixes on the devices](tide://box/Areas/App%20Development/Cosmic%20Daybook/To%20do.md?text=After%20the%20Apple%2027%20fixes%20reach%20TestFlight%2C%20check%20text%20sizes%2C%20button%20labels%20and%20exports%20on%20the%20Mac%2C%20iPad%20and%20iPhone).
