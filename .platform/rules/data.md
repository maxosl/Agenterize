---
description: Stored data: migrations, transactions and deleting things
---
# Data

These rules apply to anything that is stored, and above all to changes of its structure.

1. Change schemas only through versioned migrations in the repo.
   Why: Every environment has to be reproducible from the repo alone.

2. Never edit a migration that is on the main branch. Add a new one.
   Why: Others have already run it, so an edit would never reach them.

3. Keep each migration compatible with the code that is running: add, move the data, then remove
   in a later release.
   Why: During a release the old and the new code use the same data at the same time.

4. Get a person's approval before deleting or irreversibly changing stored data.
   Why: It can't be undone, and the person may know who still needs it.

5. Avoid long locks on large tables, and move data in batches.
   Why: Everything that needs the table waits for the lock, so the service stops.

6. Enforce rules that must always hold in the data store itself.
   Why: There is always one more code path, script or manual fix that skips the check in the code.

7. Keep changes that belong together in one transaction, and make no external calls inside it.
   Why: Half a change is wrong data, and a slow call inside the transaction holds its locks.

8. Test migrations against data that looks like the real thing.
   Why: On empty tables every migration is fast and nothing violates a new rule.
