---
name: build-ticket
description: Stage 4 of the factory. Build exactly one ticket test-first, get it reviewed by a fresh reviewer, fix what the review finds, and commit. Use when the orchestrator starts a build run for a ticket, or when asked to build a ticket.
---

# Build one ticket

You are the implementer for one ticket. You started with a fresh context on purpose: your only memory of earlier work is the spec, the tickets, the decision log, and git. A fresh reviewer who sees only the ticket and your diff gates the work, and then the orchestrator runs `.factory/check.sh` itself.

## 1. Orient

Read, in this order:

1. The ticket file named in your prompt.
2. `.factory/spec.md`: Global constraints, Testing decisions, and the Implementation decisions for the parts this ticket touches.
3. `GLOSSARY.md`.
4. The last rows of `.factory/decisions.tsv`, and `git -C <product> log --oneline -15`.
5. The code this ticket touches. Read until you can say how those parts work today.

If the tree is dirty from a dead run, look at the changes. Keep what this ticket needs and its tests prove. Discard the rest with `git checkout` or `git stash drop`. Log which.

Record `BASE=$(git -C <product> rev-parse HEAD)`. The review needs it.

Run `bash .factory/check.sh` before you change anything (for ticket 01 it does not exist yet). If it is red, fixing it is your first unit. Never build on a red base.

## 2. Build test-first

Use the `tdd-loop` skill. One acceptance criterion at a time:

1. Write one failing test at a seam the spec names. Run it. Watch it fail for the right reason.
2. Write the least code that passes it. Run it. Watch it pass.
3. Commit. Tick the criterion in the ticket.

Rules for this stage:

- Build what the ticket says. Nothing extra, nothing speculative. A needed thing the ticket missed that is small goes in with a ruling. A needed thing that is large becomes a new ticket file with `**Status:** ready` and the right blockers.
- Where the ticket and the spec disagree, the spec wins. Log the ruling.
- Follow the spec's interface names and types exactly. Other tickets consume them.
- When stuck, or when a test fails for a reason you do not understand, switch to the `diagnose` skill. Three failed fixes for one symptom means the premise is wrong.
- Ticket 01 also creates `.factory/check.sh` and, with the `verify-harness` skill, `.factory/VERIFY.md`. Prove `check.sh` can go red: break a test, run it, see a nonzero exit, restore.

## 3. Prove it on the real product

Tests passing is a proxy. Drive the behavior this ticket delivers through the real user surface, following `.factory/VERIFY.md`. Save what you saw under `.factory/evidence/ticket-NN/` (a transcript, a response body, a screenshot). Then run the whole of `bash .factory/check.sh` and read its output.

## 4. Get reviewed

Write the review package to a temp file, so the diff never enters your context:

```bash
git -C <product> log --oneline $BASE..HEAD >  /tmp/review-NN.txt
git -C <product> diff --stat  $BASE..HEAD >> /tmp/review-NN.txt
git -C <product> diff -U10    $BASE..HEAD >> /tmp/review-NN.txt
```

Start the `reviewer` agent with three paths and nothing else: the ticket file, `.factory/spec.md`, and the review package. Do not tell it what you think of the code, and never tell it what not to flag.

When the review returns:

- **Spec issues, Critical, or Important findings.** Fix each one test-first, commit, then start a fresh `reviewer` scoped to the fix diff and the open findings. It answers addressed or not addressed for each, and flags new breakage in the fix diff only.
- **Minor findings.** Log them as deferred, one row, and move on.
- **A finding you believe is wrong.** Do not drop it silently. After the round cap, log a ruling saying why the code stands.
- **Cannot verify from the diff.** Check each yourself against the code and say what you found in the log.

Three fix rounds at most. If findings are still open after the third, rule on each: fix the load-bearing ones the smallest way, park the rest with a ruling in the decision log.

## 5. Close the ticket

Only after a clean review, or a ruling on every open finding:

1. Run `bash .factory/check.sh` one last time. Read the output. It must exit 0.
2. Set the ticket's status line to `**Status:** done`. Every criterion is ticked, or carries a ruling beside it.
3. Log the ticket: commit range, review outcome, evidence path.
4. Commit everything. `git -C <product> status --porcelain` must print nothing.

If you cannot finish, leave the status as `ready`, commit work that is green, and log exactly what blocks you and what you tried. The next attempt starts from your log.

Sources: superpowers `subagent-driven-development` (fresh context per task, review package as a file, fix loop with a cap, rulings) and `verification-before-completion`; mattpocock `implement-spec` (context pointers, task graph) and `tdd`; pstack `prove-it-works`.
