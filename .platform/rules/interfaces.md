---
description: HTTP, RPC, events and anything else others call: definitions, compatibility, input and errors
---
# Interfaces

These rules apply to everything that others call or read: HTTP, RPC, events, files and libraries.

1. Keep a machine-readable definition of every new or changed interface in the repo, and test that
   the code matches it.
   Why: Consumers build on the definition, and one that isn't tested soon stops being true.

2. Don't break existing consumers: add optional parts, and don't remove, rename or change meaning.
   Why: You can't update all of them at the same moment, and you may not know them all.

3. If a break is unavoidable, add a new version and keep the old one until a person agrees to
   remove it.
   Why: Consumers need time to move, and only a person can find out whether they have.

4. Validate every input at the edge, including size.
   Why: Bad data is cheapest to reject before anything has been done with it.

5. Return errors in one documented shape, with a stable code and no internal details.
   Why: Clients act on the code, and attackers learn from the details.

6. Let clients repeat a create or change request safely.
   Why: Networks lose answers. The client can't know whether its request was carried out, so it
   will send it again.

7. Limit and page every list.
   Why: Lists grow until one request takes the service down.
