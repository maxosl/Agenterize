---
description: Settings that differ between environments
---
# Configuration

These rules apply to anything that differs between environments, such as addresses, limits and
credentials.

1. Read it from the environment.
   Why: The same build has to run everywhere, or what you tested isn't what you release.

2. Check all settings at start, and stop with the name of any that is missing or wrong.
   Why: A failure hours later, in the one path that needs the setting, is much harder to trace.

3. Document each setting in an example file, without real secrets.
   Why: Others have to be able to run it without asking you.

4. Give defaults only where they are safe in production.
   Why: Someone will forget to set it, and that must not switch off a protection.

5. Don't branch on the environment's name. Use a setting for the behaviour.
   Why: Otherwise production runs code that no other environment ever ran.
