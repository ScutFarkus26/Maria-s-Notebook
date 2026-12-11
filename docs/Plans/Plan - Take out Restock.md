# Take out Restock

> **Done 2026-12-10** (d124b9b18). Merged to main at Danny's word before the full test run and the Mac build; those run with the `today-two-halves` merge. Not yet on TestFlight.
> In short: take Restock (staples, office run, order list) out of Cosmic Daybook and the Daybook Assistant, keeping every record it holds.

## Why

Danny asked on 2026-12-10 to remove the Restock section from both apps, as part of whittling the app down to its essentials.

## What goes

- **Notebook:** the Restock page (`Supplies/` views and sheets, `Orders/Views`), `RestockService`, `OrderService`, the order-request email and link-title code, the Today day card (`TodayRestockLoader`, `RestockDigest`), the sidebar row and its badge, Settings › Look and Feel › Order requests, "Open Restock" in the Open Section Siri intent, and the one-time `RestockLevelBackfill` (launch and after a restore).
- **Claude tools:** `list_supplies`, `adjust_supply`, `mark_supplies` (63 tools). Each answers with a retired sentence, as do the older `list_orders`, `add_order_items` and `update_order_items`.
- **Assistant:** the Restock tab and its model, the three Siri App Shortcuts ("We're out of…", "We're low on…", "Add to the office run"), `SupplyAppEntity`, the Sample Class's shelf.

## What stays

- The entities `Supply`, `SupplyTransaction` and `OrderItem`, their classes (`CDSupply`, `CDSupplyTransaction`, `CDOrderItem`) and `RestockModels.swift` (their enums), the model, `CoreDataStack.sharedEntityNames`, the backup rows and format, the dedup merges and the share set-up report. No schema change, no backup bump, no CloudKit deploy, and no data deleted.
- The `.supplies` and `.orders` navigation raw values, now aliases that open Today.
- `ClassroomStores.destinationStore`, moved out of `RestockService`: attendance email, names and Schedules use it.
- Today's day-card section stays, with no card in it, because the Today in two halves work is rebuilding the same files; it can go once that has merged.

## Checks

- Compile check of both schemes' test bundles (`build-for-testing`), no tests run here: the `today-two-halves` thread does the merge, the full suites, both platform builds and TestFlight.
- Tests of removed code were deleted; `MCPToolRegistryTests`, `NavigationGroupTests`, `SettingsSearchTests`, `TodaySectionVisibilityTests` and the Assistant suites that only touched Restock in passing were updated. `RestockShareMigrationTests` and the backup golden stay as they were.
