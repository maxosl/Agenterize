---
description: Calls to anything outside this process: timeouts, retries, and what happens when it is down
---
# External calls

These rules apply to any call to something outside this process, such as another service, a data
store or a queue.

1. Set a connection timeout and a total timeout on every call.
   Why: A call without one can hold its caller forever, and enough of them stop the whole service.

2. Make each timeout shorter than the caller's own.
   Why: Otherwise the caller gives up first, and the work still going on is wasted.

3. Retry only failures that may pass, and only operations that are safe to repeat.
   Why: Repeating a rejected request changes nothing, and repeating an unsafe one does its effect
   twice.

4. Limit the attempts, and wait longer between them with a random part.
   Why: Clients that all retry at the same moment keep a struggling system down.

5. Retry at one layer only.
   Why: Three attempts at each of three layers become twenty-seven calls.

6. Decide and test what callers get while the other system is down: an error, older data or a
   queued request.
   Why: If you don't decide, the outage does, usually with the worst of the three.

7. Stop calling for a while after repeated failures if calls are frequent.
   Why: It gives the other system room to recover, and your own callers get a quick answer.

8. Check answers before using them.
   Why: Other systems change without telling you, and a wrong value does more harm the further it
   gets.
