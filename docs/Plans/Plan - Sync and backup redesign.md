# Sync and backup redesign

> **Working on it.**
> In short: Settings › Sync and backup becomes one plain grouped form (a status line, iCloud, Backups, one Advanced link), with a two-step restore sheet and an Advanced screen for everything rare; approved by Danny ("Love it. Apply all", 2026-12-04).

Mockups: https://claude.ai/artifact/XLKKBca6hM5dXsfVjVpwmi (boards 2, 4–8). Branch `sync-backup-redesign`.

## Build spec

Choices settled (approved with "apply all"):
1. Backup schedule (timed backups, hours, keep count) and "Include note photos" move under Advanced. Not removed.
2. "Move settings to another device" stays, under Advanced.
3. The "Sync problems" page is cut; its useful facts (pending changes, last error) fold into Sync history / Sync details. "Send changes now" goes (duplicate of Sync Now).
4. Status uses a plain 8-10 pt dot plus words, on the page. The sidebar's sky icon may stay in the sidebar for now.

### Main page (Settings > Sync and backup), all platforms
SwiftUI Form with .formStyle(.grouped) on every platform. Delete the custom cards, tiles, 2x2 grid, tinted boxes and colored titles from this page.

1. Status (untitled section, top). Dot + one bold line + one grey line. Healthy: "Your notebook is safe" / "Synced 2 minutes ago · Backed up yesterday, 4:10 PM" (may wrap on iPhone). This is the ONLY place sync/backup problems show on the page, one at a time, with at most one fix button. States:
   - All good (green): "Your notebook is safe".
   - Syncing (small spinner): "Syncing…" / "Sending your latest changes." + backup line.
   - Backing up (spinner + bar): "Backing up… 42%" / "Keep the app open for a moment." (restore: "Restoring… 42%").
   - Offline (grey): "Offline" / "Your changes are saved on this device and will sync when you're back online."
   - Sync off (grey): "Only on this device" / "Backups are your other copy. Last backup: <relative>." + [Back Up Now].
   - Sync switched but not yet applied: "Sync turns on/off when you quit and reopen Cosmic Daybook." (grey). Never show "sync is on" while the switch says off.
   - Unknown health: "Checking iCloud…" (grey), not "on".
   - Not signed in (orange): "Not signed in to iCloud" / "Your notebook is safe on this device. Sign in to sync again."
   - iCloud full (orange): "iCloud storage is full" / "Your notebook is safe on this device, but changes aren't reaching your other devices."
   - Warning (orange): keep current "having trouble" wording, ending "Your notebook is safe on this device."
   - Stopped/error (red): "Sync has stopped" / "Your notebook is safe on this device. If it keeps happening, see Advanced." + [Try Again]. Replaces the separate stopped banner, error row and "Recent sync problems" boxes on the main page. A problem disappears once sync recovers.
   - No backup yet: grey with [Back Up Now]; orange only when sync is off or failing.
   - Backup old: grey "Last backup: 12 days ago" while sync is healthy; orange only if sync is off or failing.
   - Backup failed (orange): "Couldn't back up" / "<reason>. Your notebook isn't affected." + [Try Again].
   - Backup done: status updates to "Backed up just now". Drop the duplicate success toast; the iCloud-still-downloading warning shows as the grey line, never truncated.
   - Remove the dead "open Troubleshooting" text (CloudKitStatusSettingsView.swift ~:255); point to Advanced.
2. iCloud section: "Sync with iCloud" switch (keep the turn-off confirmation); Sync Now (Mac: row "Status" with value "Up to date" and a trailing "Sync Now" push button; iOS: accent text row "Sync Now"). Footer: "Keeps this notebook the same on your Mac, iPad and iPhone."
3. Backups section: Back Up Now (Mac: row "Last backup" value + prominent "Back Up Now", the only prominent button on the page; iOS: accent text row); "Back up automatically" switch, which must govern ALL automatic backups (make the timed-backup switch depend on it); "Backup folder" row with folder name and Change… / Show in Finder (Mac) / Reset to iCloud Drive; "Restore from a Backup…" row opening the restore sheet. Footer: "A backup is a copy you can go back to. Lesson files and PDFs aren't included."
4. "Advanced and troubleshooting >" single link row, last.
Keep Mac drag-and-drop of a backup file if cheap; it opens the same restore sheet at step 2.

### Restore sheet
Step 1 "Restore": "Choose the backup to go back to. Nothing changes until the next step." Section "Automatic backups": newest first, latest marked "Latest", up to 3 then "Show All". Section: "Choose a Backup File…" with footer "For a backup you saved somewhere else, such as Files or a USB drive."
Step 2: card "Backup from <date>" with the counts the existing restore preview computes. Section "How should it come back?": two checkmark rows: "Add what's missing" (default; = merge) "Brings back anything deleted since. Lessons, work and to-dos go back to the backup's version." and "Replace my notebook" (= replace) "This device goes back to exactly how it was <date>." Footer "A copy of your notebook as it is now is saved first, so you can undo this." ONLY if the code really makes a pre-restore safety backup (check BackupTransactionManager); otherwise word it honestly. Big "Restore" button. Replace gets one confirmation with a "Replace" button and Cancel (Cancel not default). Reuse existing RestorePreview logic and BackupService modes. The word "Import" disappears from restore.

### Advanced screen
- Sync: "Sync details" (current Details rows incl. raw error text) and "Sync history >" (value "No problems" or a count; errors marked; keep Clear + confirmation; absorb pending-changes count and last error from the cut Sync problems page).
- Backup schedule: "Also back up every N hours" switch (+ hours picker when on), "Keep: Last N backups", "Include note photos". Footer: "Automatic backups already run when you leave the app. Photos make each backup larger."
- "Move settings to another device >": current Export/Import + footer on its own screen; buttons "Export Settings…" / "Import Settings…".
- Repairs: "Clean Up Leftovers…" (Mac only as today); "Re-download from iCloud…" as plain red text row (not a filled button), keeping confirmation and armed/cancel state. Footer: "Only if this device looks out of date. Throws away this device's copy and downloads a fresh one. Changes that haven't synced yet are lost."
- DEBUG only: test students, in-memory store, as today.

### Visual rules
- Text: body for rows/labels, secondary for values, system section header/footer styles. No caption2, no bold titles inside the form, .monospacedDigit() on numbers.
- Color: system colors only. Accent only on pressable things. Green/orange/red only for status dots. Red text only for Re-download.
- Spacing: the system Form's; no custom paddings. iOS: regular control size, 44 pt min rows, words on every button (no icon-only Sync button, no tiny "x").
- Mac: readable form width (~460–560 pt), labels left, controls trailing at natural width; never full-width buttons.
- No icons in section headers or rows.
- Sentence case, except Apple button title case ("Back Up Now", "Sync Now").
- One term each: "Sync Now"; "quit and reopen Cosmic Daybook"; "backup folder".

### Keep working
Settings search (SettingsCopy.swift anchors .backups, .syncHistory, .maintenance, .cleanUp, .settingsTransfer, .iCloud) must still find and scroll/navigate to each item, including ones moved to Advanced. Sidebar dashboard attention row and Back Up Now menu command keep working. Every existing capability stays reachable; no data, sync or backup logic changes.

## Decisions made while building

- **Restore footer.** The spec's "a copy is saved first, so you can undo this" isn't true: the safety copy is made for Replace only and deleted once the restore works. The footer says "A restore can't be undone. To keep a copy of your notebook as it is now, back up first.", and Replace adds "If the restore stops partway, your notebook is put back as it was."
- **Replace asks once more** ("Replace" or Cancel) before it runs. Add what's missing doesn't.
- **Two checkmark rows** ("Add what's missing", "Replace my notebook") replace the Merge/Replace picker. The counts come from one read of the backup for both ways, so switching is instant. The word "Import" is gone from the restore.
- **The restore list shows automatic backups only.** A Back Up Now copy is found with Choose a Backup File….
- **Backup problems live on the status line.** A failed Back Up Now no longer shows an alert, and the "Backed up" toast is gone: the status line says it (with Try Again, or the first-download warning).
- **"Back up automatically" governs the timed backups too**, so turning it off stops the every-N-hours backups (`AutoBackupManager.timedBackupsRun`).
- **Search.** "Backup schedule" is a new search group; "Sync problems" is now "Sync details and history" and "Database maintenance" is "Repairs". On iPhone, a search result inside Advanced opens Advanced; on Mac and iPad the Advanced row is outlined instead, so the sidebar isn't covered.
- **Moved into Advanced:** Library check, the classroom-share hold message (in Sync details) and the "sync stopped" advice (Sync details and Repairs). There was no "Test students" debug item to move; the in-memory store row (debug builds only) sits in Repairs.
- **Mac backup folder** is a "Change…" menu (Choose Another Folder…, Show in Finder, Reset to iCloud Drive).
- **Not checked on screen:** the restore sheet's second step (the simulator's Files picker can't reach the app's own backups), the Mac page, and the iPad layout.
