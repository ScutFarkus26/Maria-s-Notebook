# Library clean-up, safely

> **Not started.**
> In short: the library clean-up (renames, merges, moves) is applied in small batches, each checked by a before-and-after count of every child's records, tried first on a copy of the notebook, with an exact undo; nothing is deleted.

Asked by Danny on 2026-12-04: "apply the library clean up very carefully so no student records get lost … compare before and after to confirm all student records are accurate and nothing was lost." The tools are built on branch `library-essentials` (see `Plan - Library essentials.md`); the clean-up itself runs later by chat, after Danny reads the album clean-up list and approves each batch.

## What can and can't lose records

- **Renames can't.** Every record points to a lesson by its id, not its name. Renaming a lesson or a strand changes no record. (Old records keep the title they were given under, as a snapshot; that stays.)
- **Moves can't, once strands are records.** Moving a lesson to another strand changes no child's record. Children's current Up next strand is kept by strand id after this branch, so a rename or move no longer drops it.
- **Merges can.** Merging "Coordinate Graphs" into its twin means every record that points at the retired twin must be re-pointed. The app's existing duplicate merge (`DataCleanupService.mergeLesson`) only re-points notes and lesson plans; it misses presentations, work, year-plan entries, check-ins, recall checks, prerequisites and the Up next marks. It is not used for this.

## The safeguards

1. **Nothing is deleted.** A merged-away lesson is retired: hidden from the library and pickers, but kept with its id. It is deleted only when Danny says so, after the final check (weeks later is fine).
2. **One merge tool that knows every link.** `merge_lessons` (MCP, using the same service an in-app Merge would) re-points every reference to the retired lesson: presentations, plans (lesson assignments), work and its check-ins, notes, year-plan entries, recall checks, sample works, attachments, other lessons' prerequisites and related lessons, the Up next marks (not ready, held, picks), and the album link. Old `cosmicdaybook://lesson/<id>` links (Tide rows) keep opening the kept lesson through a forwarding table.
3. **Same child, same lesson, twice?** If a child has a presentation on both lessons, both records are kept and both point at the kept lesson. Nothing is combined automatically; the tool lists these for Danny.
4. **A dry run first.** Every batch runs with `dry_run: true` first and prints, child by child, exactly which records will move, so Danny approves the real list, not a summary.
5. **A census before and after.** A read-only `library_census` tool lists every child's records (lesson, kind, date, state, record id) with totals per kind and a fingerprint. The rule each batch must pass:
   - the same record ids exist before and after (none missing, none new);
   - every record that pointed at a retired lesson now points at the kept one, and no other record changed lesson;
   - each child's totals per kind are unchanged;
   - renames-only batches: the census is identical except names.
6. **Tried on a copy first.** Before the live run, the batch runs on a copy of the notebook made from the fresh backup (restored into a test store, never the real one). Its after-census must pass the rule. The live run's after-census must then match the copy's exactly.
7. **A fresh backup and an exact undo.** `create_backup` right before each batch. The merge tool also writes an undo list (each record id and the lesson it pointed at), so one batch can be reversed exactly without restoring the whole notebook.
8. **Check again after sync.** The next morning, a census on the Mac again (after the iPad and iPhone have synced) must still match, to catch a device that saved an older copy over the change.

## Order of the batches

| Batch | What | Record risk | Check |
| --- | --- | --- | --- |
| A | Spelling and style renames | None | Census identical except names |
| B | Names that read alone | None | Census identical except names |
| C | Merges, a few pairs per batch, each pair approved | Records re-pointed | Full rule, copy first, undo list |
| D | Misfiled lessons and teacher notes | None (notes have no records; any found are listed first) | Census identical except strand / kind |

Teacher notes: before an entry is marked "for you, not a lesson", the census lists any child records already on it. If there are any, Danny decides (keep as a lesson, or move the records to a real lesson by a merge-style re-point).

## When

After `library-essentials` is merged and on Danny's Mac (the strand records and the tools need it), on a day without lessons, with the iPad and iPhone synced first.

## Progress

- [ ] `library_census` (read-only) and `merge_lessons` (dry run, undo list, forwarding table) built and tested on in-memory data
- [ ] Album clean-up list read by Danny
- [ ] Batch A
- [ ] Batch B
- [ ] Batch C
- [ ] Batch D
- [ ] Next-morning census after sync
- [ ] Retired lessons deleted (only on Danny's word)
