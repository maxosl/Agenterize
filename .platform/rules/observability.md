---
description: Services and workers: logs, health checks and measurements
---
# Observability

These rules apply to any service or worker.

1. Write structured logs to standard output, with a level and a request or job identifier.
   Why: During an incident machines have to search them, across many processes.

2. Never log secrets or personal data.
   Why: Logs are copied to more places and read by more people than any data store.

3. Log each failure once, where it is handled, with its cause.
   Why: The same failure logged at every layer hides which one came first.

4. Offer separate checks for "running" and "ready for work".
   Why: A service that waits for its dependency shouldn't get work, but restarting it wouldn't
   help.

5. Measure rate, errors and duration for requests and jobs, and the length and age of queues.
   Why: These show trouble before users report it.

6. Pass identifiers across calls and messages.
   Why: Then one request can be followed through every service it touched.

7. Keep metric labels to a small set of values.
   Why: Every new value is stored as a series of its own, so a label such as a user's identifier
   overloads the system that keeps them.
