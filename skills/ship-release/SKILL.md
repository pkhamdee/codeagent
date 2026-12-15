---
name: ship-release
description: Factory stage after verify. Turn a verified, deployable product into a release: docs a stranger can follow, a changelog, a version, and a release note whose Attention section the human reads before approving production. The conductor then cuts a release candidate, promotes it to QA, and after the human approves, releases and promotes it to prod. Use when the factory conductor starts a ship run, or when asked to cut a release.
---

# Ship the release

The product is verified and running in dev. Shipping makes it usable by someone who was not here, and reviewable by the human who approves production. The release note is what they read at that checkpoint.

You prepare the release on the run's branch. The conductor does the rest, after the gate passes, as in pkhamdee/eshop-infra's tag-based release workflow: it merges your branch, cuts `release/<major>.x` and a candidate tag `vX.Y.Z-rc.N`, promotes the candidate to QA and smoke-tests it, shows the human your Attention section, and only on their approval tags `vX.Y.Z` on the same commit, publishes the GitHub Release from `.factory/RELEASE.md`, and promotes it to prod. You never push, tag, release, or deploy.

## 1. Confirm the base

Read `.factory/verify-report.md`. Its verdict must be `VERIFIED`, for `origin/main` or an ancestor with only docs since. The one exception is a Human direction in Carried forward to release anyway, together with the open issues the human was told about. Then the verdict and each open issue come first under Attention. An open issue the human was not told about stops the stage. A red `check.sh` always does. Run `bash .factory/check.sh`. If either fails, stop and log it. Do not ship around a red check.

## 2. Docs a stranger can follow

Use the `writing` skill. Write or tighten `README.md`:

- What it is and who it is for, in two sentences.
- Quickstart: the exact commands from an empty machine to the first useful result, with the output to expect.
- Usage: each First release behavior with one real example.
- Configuration and data: where state lives, and how to reset it.
- Development: how to run `check.sh`, where the spec lives, that tickets are the repo's `factory:ticket` issues, and that every change lands on `main` by pull request from an `issue/<n>-<slug>` branch.
- Deployment: the three environments and their URLs, and a pointer to `docs/deployment.md`.

If the repository is private (`gh repo view <repo> --json visibility`), a stranger's `git clone` fails: the quickstart says access is needed, and the release note's Attention says the repo is private. Then prove the quickstart. Clone your branch to a temp dir (`git clone -b <branch> <product> /tmp/ship-<slug>`) and run the commands exactly as written. Fix the README or the product until they work as written.

Add a `LICENSE` only if the idea names one. Otherwise note the gap in the release note.

## 3. Changelog and version

Write `CHANGELOG.md` with one entry for this version: what a user can now do, in their words, grouped as Added, Changed, Fixed. The version, in this order:

1. A version the human named (in the idea, or in Carried forward) wins.
2. The first release is `v0.1.0`.
3. Otherwise the next version after the newest release tag (`git tag -l 'v*' --sort=-v:refname | grep -vE -- '-rc\.' | head -1`):

Before you write a word about what has been released or deployed, read it from GitHub and save both outputs under `.factory/evidence/ship/`: `gh release list -R <repo>` and `gh api repos/<repo>/deployments --jq '.[] | "\(.environment) \(.ref) \(.created_at)"'`. An environment with no Deployment has never run the product. Do not infer that from a URL, a certificate, or the record.
   - **major** when this release breaks something a user or an operator relies on: a removed or renamed route or page, a changed response a client parses, a removed or renamed configuration variable, a data format a rollback cannot read. List each break in the release note's Attention section, first. The first `1.0.0` is a major too: it promises that later 1.x releases keep what it does. A major version gets its own release branch (`release/<major>.x`), cut by the conductor from `main`.
   - **minor** for new behavior that breaks nothing;
   - **patch** for fixes only.

In a **hotfix** (Carried forward says "patch release vX.Y.Z on release/N.x"), you work on a branch from that release branch, the version is given, the CHANGELOG gets one entry for it, and the README changes only if the fix changes what it says. The release note's Attention section says what was broken, since when (the first version that had it), and that the fix is forward-ported to `main`. Set the version wherever the stack keeps it.

## 4. Build the artifact

Produce what the brief's Release target names: an installable package, a binary, a container image, a static build. Build it from a clean clone. Run it once. Record the command and where the artifact is. Do not commit build output.

A file artifact meant for the GitHub Release (a zip of a static build, a binary, a tarball) goes in `.factory/out/assets/` in the product clone, which git ignores. The conductor uploads every file there to the release after it publishes it. Name each file with the version, like `<slug>-vX.Y.Z.zip`, and list it in the release note.

## 5. Write the release note

Write `.factory/RELEASE.md`:

```markdown
# <Title> vX.Y.Z

## What you got
Three to six lines on what the product does now.

## Try it
The quickstart, copied from the README after you proved it.

## Proof
The verify report's verdict and commit. Predicate counts. Path to the evidence.

## Attention
What deserves the human's scrutiny, most important first:
- every assumption marked as a one-way door or `needs human eyes`
- every parked review finding and every ruling that overrode a reviewer
- every high-risk ticket since the last release: each `.factory/reviews/issue-<n>-risk.md` with `Risk: high` added or changed since the last `vX.Y.Z` tag. Name it as `#<n>`, with what made it high-risk and what the adversary tried. These merged on agent review alone, so this is where the human sees them. The gate refuses a note that leaves one out
- every finding of the security scan over the whole repository, old code included: run `bash skills/factory/scripts/sast.sh <clone> all` from the factory root. Name each by its `<path>:<line>`, say whether it is real, and what was done: fixed in #<n>, a ticket filed, or why it cannot be reached. A real one that is not fixed comes first. The gate refuses a note that leaves one out
- anything INCONCLUSIVE, and any ticket the line gave up on
- decisions with weak evidence
"No flags" is a valid entry. An empty section is not.

## Not in this release
The Later list from the brief.

## Environments
dev, QA, and prod URLs (`bash skills/platform/scripts/where.sh <slug>` prints them for
this cluster); the candidate QA runs; how to roll back (from docs/deployment.md).

## Left for you
What the factory does not do: publish a package, add a license, provision secrets,
make the repository public. Give exact commands.
```

The first line must be `# <Title> vX.Y.Z`. The conductor reads the version from it and uses the first line as the GitHub Release title. Write the rest for a GitHub Release page: issue and PR numbers as `#<n>` link themselves.

State environment facts as of this run, and name the later check that settles each one (for example: "QA: settled by the release candidate's smoke test, which the conductor shows at checkpoint 4"). If prod has never run this product, say so as the first item: there is no rollback target, so a failed prod smoke test leaves the release serving until a fix-forward. Every human direction in your prompt's Carried forward lines is checked against what was built, and any departure is an Attention item. Every command or mechanism the note describes was run in this run with its output in evidence, or is written as `(not run: <why>; described from <file>)`.

Build the Attention section from the whole of `.factory/decisions.tsv`, not from memory. Then start the `cold-reader` agent on `decisions.tsv` and `RELEASE.md` and ask what a casual skim would miss. Add what it finds.

## 6. Commit

Commit everything on the run's branch. `git -C <product> status --porcelain` must print nothing. Do not tag: tag `vX.Y.Z` must not exist when you exit, or the gate fails.

Log the version, the artifact, and what is left for the human with `decision-log`, then commit again.

Sources: superpowers `finishing-a-development-branch` (verify before integrating, never ship red); pstack `show-me-your-work` (Attention section, cold review of the trail), `technical-writing`, `unslop`.
