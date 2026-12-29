---
description: Jobs, consumers and scheduled tasks: running twice, stopping halfway, failing for good
---
# Background work

These rules apply to work that no caller waits for: jobs, message consumers and scheduled tasks.

1. Make every job safe to run twice.
   Why: Almost nothing delivers a job exactly once. A job is repeated after a crash, a lost
   confirmation or a slow run.

2. Confirm a message only after its work is stored.
   Why: If the process stops in between, a message confirmed too early is lost for good.

3. Assume the process can stop between any two steps, and make a restart continue or repeat
   safely.
   Why: Every deployment and every crash does exactly that.

4. Store a change and the message that announces it together, or make the message recoverable.
   Why: Otherwise a crash between the two leaves one without the other, and nobody notices.

5. Limit attempts, then set a failing job aside where people can see and rerun it.
   Why: One job that can never succeed must not block the rest or vanish.

6. Don't rely on order unless it is guaranteed and tested.
   Why: Parallel workers and retries change the order.

7. Finish or hand back current work when asked to stop.
   Why: It keeps restarts quick, and no job has to wait until someone notices it was abandoned.

8. Log the start and end of each job with its identifier.
   Why: It shows which jobs were interrupted, and `.platform/bin/fault` waits for such a line to
   kill a worker in the middle of a job.
