---
description: Every code change: what to test, how, and with which failures
---
# Testing

These rules apply to every code change. Read them before you write tests.

1. List from the diff what could break: new behaviour, everything that uses the changed code,
   existing consumers and stored data, and each dependency failing. Test what matters.
   Why: The diff shows where the risk is. A list of functions doesn't.

2. Put the criterion's number in the name of the test that proves it, such as `ABC_2`.
   Why: `.agentize/bin/verify` finds the proof of each criterion by that number.

3. Test behaviour that can be seen from outside, not internals.
   Why: Such tests stay valid when the code is redesigned, which is when you need them.

4. Use real dependencies in containers where the risk is in talking to them.
   Why: A stand-in agrees with whatever you assumed about the real one.

5. Make sure each new test can fail, by seeing it fail once.
   Why: A test that can't fail proves nothing, and looks exactly like one that can.

6. For a change that depends on another system or runs in the background, use
   `.agentize/bin/fault` to test it unreachable, frozen, and killed in mid-work.
   Why: These are the usual outages, and each one breaks code in a different way.

7. Run tests that use `fault` where they can reach Docker. Start it in the background and wait for
   the line it prints. Once it prints `restored`, read the service's address again.
   Why: Fixed waits are too short on a slow machine, and the port can change when a container
   starts again.

8. Fix a bug by first writing a test that shows it.
   Why: It proves that you found the cause, and keeps the bug from coming back.

9. Keep tests independent of order, time and each other.
   Why: A test that fails now and then teaches everyone to ignore failures.

10. Never weaken, skip or delete a test to make it pass, unless the spec changes that behaviour.
    Why: It hides the problem from everyone who comes after you.
