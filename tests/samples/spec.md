---
description: Orders over a limit are rejected
prefix: ORD
status: active
---
# Order limits

## Request

> Reject orders over 1000.

## Assumptions

- The limit itself is allowed.

## Out of scope

- Limits per customer.

## Criteria

- ORD-1: An order over the limit is rejected
- ORD-2: An order at the limit is accepted
- ORD-3 (no test: a wording question): The names in the code say what they mean
