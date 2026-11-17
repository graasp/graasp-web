# Jobs move with their owner, on plain Oban, with no queue bridge

Core's background work moves to admin as plain Oban workers. The Ash action that triggers a Job enqueues it inside the action's transaction. Neither runtime ever writes to the other's queue: each Job moves in one step with the only thing that enqueues it. Search-index writes belong to whichever backend serves the route, so core and admin both write the same Meilisearch index while route groups are split between them. BullMQ is retired once the export Job and the index rebuild have moved, before core shuts down.

Decided in graasp-web#326 (background jobs), amending ADR 0007 (contract tests).

## What core actually runs

These are the only three Jobs:

- `item-export` / `export-folder-zip`, enqueued only by `POST /api/items/:itemId/export`. It zips the folder, stores it at `item-export/<id>.zip`, writes an `item_export_request` row and emails the member a link.
- `search-index` / `build-index`, a full rebuild of the published-items index. It is enqueued by `GET /api/items/collections/search/rebuild` (whose only caller is admin) and by `getIndex()` when the index is missing.
- `scheduled-jobs` / `rebuild-index`, the same rebuild every Monday at 03:00 (`src/jobs.ts`).

The core inventory lists 35 more write routes as enqueuing `buildIndex`. That is a false positive: the static analysis follows the index-missing fallback. Those routes write to Meilisearch **inline**, during the request (`addDocuments` / `deleteDocuments`), and core doesn't wait for the Meilisearch task to finish.

## Considered options

- **AshOban triggers** on resources: rejected. Triggers scan for rows that match a condition, which fits work driven by state, not "this action enqueues this job". Plain Oban, inserted by an Ash change inside the transaction, means a Job exists only if the write commits (the same "publish after commit" as ADR 0006). It also matches the workers admin already runs.
- **A queue bridge** (admin enqueues BullMQ jobs for Node workers, or Node enqueues Oban jobs): rejected. Each Job has a single owner, so it can move together with that owner. A bridge would add Redis to admin, which ADR 0006 keeps out, to solve a problem that doesn't arise.
- **A single writer for the search index** during coexistence (all writes routed to one backend until a handover): rejected. Writes are whole-document upserts and deletes by item id, so the last write wins whichever backend sends it, and the weekly rebuild repairs any drift.

## Consequences

- **Search writes on ported routes** go through an Oban Job enqueued in the transaction, instead of inline. Core doesn't wait for Meilisearch either, so the contract doesn't change, and the Job adds retries. Admin builds the same documents as core's `getIndexedTree`.
- **The rebuild moves first**: the Monday cron becomes an Oban cron entry, `/search/rebuild` is ported, and the index-missing fallback is reproduced. None of these has a frontend contract. This needs the Elixir search document builder, which ported write routes then reuse. Removing the cron from core only means dropping its `registerTask`, because core's `JobService` deletes repeatable jobs that aren't in its config when it boots.
- **The logged-in export** moves when `POST /items/:itemId/export` is ported. It reuses admin's existing Folder Export builder (the ADR 0001 follow-up) and keeps core's 202 `{"message":"Export started"}`, the `item_export_request` row, the storage path and the email.
- **BullMQ retires** once the export and the rebuild have both moved: core's workers process (`src/workers/entrypoint.ts`) is shut down. Redis remains for core's websocket fan-out only, and goes with core (ADR 0006).
- **Golden Files** (amending ADR 0007):
  - Each enqueue is recorded as a logical Job: a name (`export_folder_zip`) and a normalised payload. It is read from BullMQ when recording against core and from Oban when replaying against admin, and `oban_jobs` is left out of the DB diff.
  - Meilisearch writes are captured at the HTTP boundary as normalised document upserts and deletes by item id, the same way storage calls are.
  - A `drain_jobs` step runs the queued Jobs, so the effects of a worker (the export's email and storage calls) are compared as well.
- **Route groups** with Job or search effects no longer wait on anything: they follow the porting recipe. The search document builder is built once, by the first group that writes to the index.
