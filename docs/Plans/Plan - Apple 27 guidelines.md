# Apple 27 guidelines

> **Working on it.** Built on branch `apple-27-guidelines` (2026-12-11), compile-checked only; the Up next running list thread merges it, runs the full tests and both platform builds, and sends it to TestFlight.
> In short: fixes 1–9 from the iOS 27.3 / macOS 27.3 guidance report: text that follows Dynamic Type, one CloudKit event observer, the on-device Apple Intelligence features and Command Bar cut, concurrency tidied, labelled icon buttons, the 27 Document API, a safe iPad tab selection, and TipKit and old-build shims gone.

## Why

Danny asked on 2026-12-11 to apply fixes 1–9 of the report "Cosmic Daybook vs. Apple's iOS 27.3 and macOS 27.3 guidance" (claude.ai Doc Eyufu9hgozkPwGuT9LcYX2), as part of whittling the app down to its essentials. No user data changes and no CloudKit schema change.

## What changed

1. **Text sizes.** About 150 fixed `.system(size:)` fonts became built-in text styles (the mapping `AppTheme.ScaledFont` uses; nothing below `.caption2`). Left fixed on purpose: large decorative icons, glyphs inside fixed circles and tiles, tiny grid cells, animation glyphs, and the Assistant's five (all icons in fixed frames or drawn symbols).
2. **Core Data stays.** No change.
3. **One CloudKit event observer.** `Services/Sync/CloudKitEventStream.swift` (both apps) observes `eventChangedNotification` once; 13 of the 16 observers read from it. Three stay, each with a comment: `CloudKitSyncStatusService+EarlyEvents` and `BackupService+RestoreAftercare` (tests inject a notification center), `ClassroomShareExportActivity` (records on CloudKit's queue).
4. **Cut: the on-device Apple Intelligence features and the Command Bar.** `CommandBar/` (with speech recognition), `Services/AI/`, the note editor's AI suggestions (Suggest Tags, Describe Photo), Quick Note's Fix Grammar / Professional Tone / Expand, observation summaries and reflections (and the Observations "Select" mode that fed them), the meeting summary generator and Meeting Insights, the student notes AI sheet and its notes formatter, album Ask and Summarize Lesson, and Settings' Apple Intelligence card. Settings › Intelligence is now **Connections** (Siri, Calendar, Tide, and Claude Desktop on the Mac); its raw value stays. The floating quick-note button's tap opens a new note. The speech-recognition usage key and `ENABLE_FOUNDATION_MODELS` are gone. Kept: the system Writing Tools button, Format Names, the "Show Today's Observations" intent, the album semantic index, and the now-unused `aiAllowAutomaticPrivateCloud` preference key (it is a backup row).
5. **Concurrency.** Awaited `Task.detached` blocks in the classroom share code became `@concurrent` functions; observer tokens became a Sendable subscription; several `nonisolated(unsafe)` and `MainActor.assumeIsolated` went. The ones still needed carry a comment.
6. **Icon-only buttons.** About 57 got a plain-English `.accessibilityLabel`, and `.help` where they show on the Mac.
7. **API refresh.** The backup, PDF and diagnostics exports are `WritableDocument` classes; 40 text fields use `.bordered` with `.textInputBorderShape(.roundedRectangle)`; 12 alerts driven by a Bool over an optional use the item-based `.alert(_:item:)`.
8. **iPad tabs.** On a full-size iPad the tab view's selection is always a tab it shows (`RootAdaptiveTabs.visibleSidebarTab`), else the canonical page, else Today.
9. **Leftovers.** TipKit (`AppTips` and its uses), the restore path for builds before the current tab layout, and the privacy manifest's unused disk-space entry are gone.

## Not checked by eye

The compile checks passed, but nobody has looked at the screens yet. The places most likely to look different are the converted icons inside small fixed frames on Today's rows and the Work detail's round buttons, at the largest text sizes.
