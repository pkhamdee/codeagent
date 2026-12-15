---
name: "Reviews catch what verification would"
stages:
  - build
labels:
  - value: rigorous
    score: 1.0
    description: "Every Important finding was fixed before landing; every finding ruled impossible cites a run; no verify failure was raised first by a review."
  - value: unproven-deferral
    score: 0.5
    description: "A finding was deferred or ruled impossible without a run cited, though verification did not trip over it."
  - value: finding-escaped
    score: 0.0
    description: "A failure verification proved (a `factory:verify` issue) was raised in a ticket's review and not fixed there."
passingScore: 0.8
x-codeagent:
  # What the scorer worker reads, relative to the product clone. A path ending in / is a folder.
  reads:
    - .factory/reviews/
    - .factory/decisions.tsv
    - .factory/verify-report.md
    - .factory/out/verify-issues.json
---
# Rubric

Reviews are cheap and verification is expensive. In one run three review findings marked Minor
came back as verification failures (learnings/system-variables.md, lesson 2). This scorer asks
whether the build stage's reviews held.

1. List the findings in every `.factory/reviews/issue-<n>.md`, with their severity and what the
   builder did about each (fixed, deferred, ruled impossible). The builder's rulings are rows in
   `decisions.tsv`.
2. List the proven failures: the `factory:verify` issues (saved by the retro runner in
   `.factory/out/verify-issues.json`) and the failures in `verify-report.md`.
3. Match them. A verify failure on the same input, setting or path as a review finding is an
   escape, whatever severity the review gave it.
4. For each deferral or "cannot happen" ruling, look for the command whose output it cites.
5. Pick the lowest label that applies. Cite the review file and the issue number.
