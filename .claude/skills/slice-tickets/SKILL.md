---
name: slice-tickets
description: Stage 3 of the factory. Break the spec into tracer-bullet tickets with blocking edges, starting with a walking skeleton that carries the check command and the verification harness. Use when the orchestrator starts a tickets run, or when asked to slice a spec into tickets.
---

# Slice the tickets

Each ticket is built by a fresh run that has never seen this session. The orchestrator builds the frontier: any ticket whose blockers are all done. Slice so that every finished ticket leaves a product that runs.

Output: `.factory/tickets/NN-<slug>.md`, one file per ticket, committed.

## 1. Read

Read `.factory/spec.md`, `.factory/brief.md`, and `GLOSSARY.md`. Use the glossary's terms in every title and description.

## 2. Ticket 01 is the walking skeleton

Verification comes before features. Ticket 01 delivers the thinnest end-to-end path through every layer, plus the machinery every later run depends on:

- The project builds and starts from an empty checkout with one documented command.
- One trivial behavior works end to end through the real user surface.
- `.factory/check.sh` exists, is executable, and exits 0 only when the build, the linter or type checker, and the whole test suite pass. It must fail on a failing test. It installs what it needs or says exactly what is missing. The orchestrator runs it after every ticket.
- `.factory/VERIFY.md` exists, written with the `verify-harness` skill: how to launch the product, drive it like a user, capture evidence, and clean up.
- The ignore file, formatter, and test runner are set up per the spec's Global constraints.

## 3. Slice vertically

- Each ticket cuts a narrow but complete path through every layer it needs: data, logic, interface, tests. Never one layer across the product.
- A finished ticket is demoable through the user surface on its own.
- A ticket fits in one fresh context window. If you cannot hold its whole diff in your head, split it.
- Order by risk. The ticket most likely to prove the design wrong goes right after the skeleton.
- Prefactoring that makes a later ticket easy is its own ticket, placed first.
- A wide mechanical change that cannot land green in one slice runs as expand, migrate in batches, contract, each a ticket.

Give each ticket its blocking edges: only the tickets that truly gate it. Fewer edges means the line keeps moving when one ticket is given up on.

## 4. Pin what the spec implies

For each line under the spec's Review focus, add an acceptance criterion to the ticket that owns that code. Every user story and every Done predicate must be owned by some ticket's criteria. The last ticket is the release polish the brief requires: the README quickstart, first-run and empty states, and the error messages a user will see.

## 5. Write each ticket

```markdown
# NN: <Title>

**Status:** ready
**Blocked by:** None
**Stories:** 3, 4, 11

## What to build
The end-to-end behavior this ticket makes work, from the user's point of view.

## Interfaces
- Consumes: what it uses from earlier tickets, with exact names and types.
- Produces: what later tickets rely on, with exact names and types.

## Acceptance criteria
- [ ] Each one observable through a seam the spec names, or through the user surface.

## Notes
Constraints from the spec that bind this ticket, copied with their exact values.
```

`**Blocked by:**` is `None` or a comma list of earlier ticket numbers such as `01, 03`. `**Status:**` starts as `ready`. The orchestrator parses both lines, so keep them exactly in this form.

Keep file paths and code bodies out. Give interface names, types, and exact values. The builder writes the body.

## 6. Self-check, log, commit

- Coverage: walk the spec's user stories and the brief's Done predicates. Each maps to a criterion in some ticket.
- Consistency: a name produced by one ticket is spelled the same where another consumes it.
- Each criterion can fail.
- No ticket is blocked by a later ticket.
- Log the slicing decisions that were not obvious with `decision-log`.
- Commit: `tickets: NN slices`.

Sources: mattpocock `to-tickets` (tracer bullets, blocking edges, frontier, expand and contract); superpowers `writing-plans` (interfaces block, right-sizing, self-review); pstack `figure-it-out` (harness before features, riskiest first).
