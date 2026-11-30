---
name: verify-product
description: Stage 5 of the factory. Prove the finished product against the brief's done predicates by driving it like a user, then let adversaries try to break it, and file a ticket for every proven failure. Use when the orchestrator starts a verify run, or when asked whether a product is really done.
---

# Verify the product

Every ticket passed its own gate. That proves the pieces. This stage proves the whole, on the real artifact, against what the human asked for. You did not build this product, so trust nothing you did not run in this session.

Output: `.factory/verify-report.md`, evidence under `.factory/evidence/verify/`, and one ticket per failure. All committed.

## 1. Start from an empty machine

Clone the product repo into a temp dir and work from the clone: `git clone <product> /tmp/verify-<slug>`. A product that only works in the directory where it was built is not done. Follow the README, and only the README, to install and start it. Every step the README leaves out is a finding.

Run `bash .factory/check.sh` in the clone.

## 2. Check each done predicate

For each `- [ ]` under Done means in `.factory/brief.md`:

1. Drive the product through the real user surface, per `.factory/VERIFY.md`. Use the real path a user takes, never an internal function or a test-only entry point.
2. Capture the action and the resulting state under `.factory/evidence/verify/`. Check side effects too: the file written, the row inserted.
3. Give a verdict:
   - `VERIFIED`. You ran it and saw the predicate hold.
   - `NOT VERIFIED`. You ran it and it failed.
   - `INCONCLUSIVE`. You could not run it. Say what stopped you. Inconclusive is not a pass.

When something passes too easily, suspect the way you observed it before you trust the product.

## 3. Walk the user stories

Walk the spec's user stories the same way, in batches. Pay most attention to first run from an empty state, bad input, and the failure paths. Check each line of the spec's Review focus.

## 4. Interrogate

Use the `interrogate` skill. Adversaries attack the product, and only findings proven by a run survive. Give them the brief's intent and the clone path.

## 5. File tickets

For each `NOT VERIFIED` predicate, failed story, and surviving finding, write a new ticket in `.factory/tickets/` with the next free number, `**Status:** ready`, and the right blockers. Use the format in the `slice-tickets` skill. In What to build, give the exact command that shows the failure, what it printed, and what the brief or spec requires. Merge failures that share a root cause into one ticket.

For each `INCONCLUSIVE`, file a ticket that makes it verifiable (a missing fixture, a harness gap).

Polish that the brief does not require is not a ticket. Write it under Notes for the human.

## 6. Write the report

```markdown
# Verification report

Verdict: VERIFIED
Commit: <sha verified>

## Done predicates
| # | Predicate | Verdict | Evidence |

## User stories
Counts, and a row for every story not verified.

## Interrogation
Findings that survived, with the command and output. Count of dropped findings and why.

## Tickets filed
## Notes for the human
```

The `Verdict:` line is exactly one of `Verdict: VERIFIED`, `Verdict: NOT VERIFIED`, `Verdict: INCONCLUSIVE`, on a line of its own. The orchestrator parses it.

- `VERIFIED` only when every predicate is verified, no surviving finding breaks the brief's intent, and no ticket is open.
- Otherwise the worst verdict present. The orchestrator sends the product back to build and runs this stage again afterward.

Never relax a predicate to reach `VERIFIED`. If a predicate is wrong or cannot be met as written, say so in the report, keep the verdict honest, and file a ticket that states the conflict.

## 7. Log and commit

Log the verdict and each ticket filed with `decision-log`. Commit: `verify: <verdict>, N tickets`. Remove the temp clone.

Sources: pstack `figure-it-out` (three verdicts, whole checked against the predicate), `create-verification-skill` (proof standards), `interrogate`, `prove-it-works`; superpowers `verification-before-completion`.
