---
name: decision-log
description: Keep the product's decision trail, one TSV row per decision with evidence. Use in every factory run, and whenever work will be reviewed by a human who was not watching.
---

# Decision log

The human reviews the product after stepping away. The trail plus the diff is what lets them trust it. One log per product, at `<product>/.factory/decisions.tsv`, committed with the work.

## Write a row

From the factory root:

```bash
.claude/skills/decision-log/scripts/log.sh <product>/.factory/decisions.tsv <phase> "<decision>" "<why>" "<evidence>" "<result>"
```

The helper stamps the time, writes the header on first use, and strips tabs and newlines.

- **phase.** The stage, or the stage and ticket issue: `spec`, `build:#12`.
- **decision.** What you chose or did, one line.
- **why.** The reason in plain words. If a principle drove it, name it.
- **evidence.** A pointer that resolves: a commit SHA, a `file:line`, a path under `.factory/evidence/`, an issue or pull request as `#<n>`. Never a paragraph.
- **result.** The outcome: `tests green`, `reverted`, `open`, `INCONCLUSIVE`.

## What earns a row

- The first row of every run, phase `start`, naming the stage and attempt.
- A fork, and which way you went.
- A ruling: something the idea, spec, or ticket left open that you decided. Write the why as `Ruling: <what> because <why>. If wrong: <what it costs>`.
- A departure from a required control in `.factory/security-review.md`. You may not rule this yourself: it is a stop. Log it only once the human has directed it, with result `against-control` and their words in the why (`Human direction: <verbatim>`). The build gate refuses the row without them, and the ship gate makes the release note's Attention quote it.
- A unit finished, with its verification result.
- A revert or a pivot, with what triggered it.
- A check or gate you changed, and why it was wrong before.
- Anything you could not verify, with result `INCONCLUSIVE`.

Skip the trivial. Log decisions, not keystrokes.

## Rules

- Append only. A wrong row gets a new row that supersedes it. Never edit or delete a row.
- Write the way you would tell a teammate. Plain words, concrete actions.
- Write the row when the decision happens, not at the end of the run.

## Audit before you exit

Read back the rows this run wrote. Each must map to something that happened, and each evidence pointer must resolve. A fork that shaped the work and is not in the log is a gap. Add it.

Source: `show-me-your-work` from pstack, with the ruling format from superpowers `subagent-driven-development`.
