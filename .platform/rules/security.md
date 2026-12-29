---
description: Always: secrets, permission checks, untrusted input and access
---
# Security

These rules apply to every change.

1. Keep secrets out of code, logs, errors, tests and examples.
   Why: All of them are copied and shared, and a secret that was seen once has to be replaced
   everywhere.

2. Check on the server that this caller may do this to this object, on every request.
   Why: Knowing or guessing an identifier isn't permission.

3. Deny by default.
   Why: There will be a case nobody thought of, and it has to end in a refusal.

4. Treat everything from outside as untrusted, including files, headers, messages and stored user
   text.
   Why: Any of them can carry an attack, also long after it was stored.

5. Pass values to queries, commands and templates as parameters, never by joining text.
   Why: Joined text lets a value become part of the command.

6. Check destinations that users supply before calling them.
   Why: They can point at internal systems that trust calls from this service.

7. Use established libraries for passwords, tokens and encryption.
   Why: Home-made ones work in every test and fail quietly against an attacker.

8. Give each component only the access it needs.
   Why: It limits what one mistake or break-in can reach.
