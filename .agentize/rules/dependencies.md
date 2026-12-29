---
description: Adding a library, service or tool
---
# Dependencies

These rules apply when you add a library, a service or a tool.

1. First check whether the repo or the standard library already covers it.
   Why: Every dependency has to be updated, checked and understood from then on.

2. Choose one that is actively maintained: a recent release, and security reports that get
   answers.
   Why: An abandoned one becomes yours to fix.

3. Check that its licence fits the project.
   Why: It may forbid your use, and that is expensive to find out late.

4. Pin the exact version and commit the lock file.
   Why: Builds have to give the same result tomorrow and on another machine.

5. Prefer what fits the spec and what the repo already uses.
   Why: One more technology is one more to run, learn and repair.

6. Record a new service, framework or major library in `.agentize/project/decisions/`: the choice, the
   alternatives and the reason.
   Why: The next person will ask, or replace it without knowing why it is there.
