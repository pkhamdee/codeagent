---
name: Release note claims are proven
stage: ship
reads: .factory/RELEASE.md .factory/verify-report.md .factory/evidence/ CHANGELOG.md
passing: 0.8
labels:
  - proven | 1.0 | Every claim in the release note about what works, how to roll back, or what the environment provides is backed by evidence from this run.
  - unsupported | 0.4 | A claim has no evidence in this run, though nothing shows it is wrong.
  - false | 0.0 | A claim is contradicted by the record: by evidence, the verify report, a Deployment, or the ledger.
---
# Rubric

The human approves production reading the release note's Attention section. In one run it
described a rollback a first release does not have (learnings/myweather.md, lesson 4). Check each
claim the way the human would have to trust it.

1. List every factual claim in `RELEASE.md`: features that work, known issues, rollback steps,
   environment facts, versions.
2. For each, find the evidence in this run: a file under `.factory/evidence/`, a line of
   `verify-report.md`, a `decisions.tsv` row with a command's output, or a GitHub Deployment.
3. A claim about rollback needs an earlier release in prod to roll back to; a claim about the
   environment needs a run on that environment.
4. Pick the lowest label that applies. Cite the claim's line and the evidence, or say none exists.
