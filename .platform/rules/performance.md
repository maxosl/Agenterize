---
description: Paths with real load, and data that grows
---
# Performance

These rules apply to paths with real load, and to anything that handles growing data.

1. State the expected load and an acceptable response time in the spec. If unknown, write down the
   assumption.
   Why: Without a target nobody can say whether the code is fast enough.

2. Prove a target with a test that generates the load, as a numbered criterion.
   Why: Estimates of speed are often wrong, in both directions.

3. Limit every result, batch, upload and in-memory collection.
   Why: One without a limit works until the data has grown, and then fails for everyone at once.

4. Limit every queue and pool, and decide what happens when it is full.
   Why: Otherwise the memory runs out, and that decides.

5. Avoid one query or call per item in a list.
   Why: Its time grows with the data, which stays invisible with the few items in a test.

6. Support frequent queries with an index, and check that it is used.
   Why: Reading a whole table is fast on test data and slow in production.

7. Add a cache only for a measured need, with a stated lifetime and way to refresh.
   Why: Old data is a new kind of bug, and it is hard to reproduce.
