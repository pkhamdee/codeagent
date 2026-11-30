---
name: ship-release
description: Stage 6 of the factory. Turn a verified product into a release, with docs a stranger can follow, a changelog, a version tag, and a release note that tells the human what to look at. Use when the orchestrator starts a ship run, or when asked to cut a release.
---

# Ship the release

The product is verified. Shipping makes it usable by someone who was not here, and reviewable by the human who was asleep. The release note is the first thing they read.

Your prompt names the release target. `local` means everything stays on this machine. `github` means the human authorized a private GitHub repo and a release for this idea. Anything beyond the target is not yours to do.

## 1. Confirm the base

Read `.factory/verify-report.md`. Its verdict must be `VERIFIED`, for the commit you are on or an ancestor with only docs since. Run `bash .factory/check.sh`. If either fails, stop and log it. Do not ship around a red check.

## 2. Docs a stranger can follow

Use the `writing` skill. Write or tighten `README.md`:

- What it is and who it is for, in two sentences.
- Quickstart: the exact commands from an empty machine to the first useful result, with the output to expect.
- Usage: each First release behavior with one real example.
- Configuration and data: where state lives, and how to reset it.
- Development: how to run `check.sh`, and where the spec and tickets live.

Then prove the quickstart. Clone the repo to a temp dir and run the commands exactly as written. Fix the README or the product until they work as written.

Add a `LICENSE` only if the idea names one. Otherwise note the gap in the release note.

## 3. Changelog and version

Write `CHANGELOG.md` with one entry for this version: what a user can now do, in their words, grouped as Added, Changed, Fixed. The first release is `v0.1.0` unless the idea says otherwise. Set the version wherever the stack keeps it.

## 4. Build the artifact

Produce what the brief's Release target names: an installable package, a binary, a container image, a static build. Build it from a clean clone. Run it once. Record the command and where the artifact is. Do not commit build output.

## 5. Write the release note

Write `.factory/RELEASE.md`:

```markdown
# <Title> v0.1.0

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
- anything INCONCLUSIVE, and any ticket the line gave up on
- decisions with weak evidence
"No flags" is a valid entry. An empty section is not.

## Not in this release
The Later list from the brief.

## To publish
What is left for the human to do: push, publish, deploy, add a license, set secrets.
Give exact commands.
```

Build the Attention section from the whole of `.factory/decisions.tsv`, not from memory. Then start the `cold-reader` agent on `decisions.tsv` and `RELEASE.md` and ask what a casual skim would miss. Add what it finds.

## 6. Tag

Commit everything, then tag the release commit: `git -C <product> tag -a v0.1.0 -m "v0.1.0"`. The tag must sit on HEAD with a clean tree. If you commit again, move the tag to the new HEAD before exiting.

## 7. Publish, only as far as the target allows

- `local`. Stop here. The To publish section tells the human the rest.
- `github`. Create a private repo with `gh repo create <slug> --private --source <product> --push`, push the tag, and create the release with `gh release create v0.1.0 --notes-file .factory/RELEASE.md`. Never make a repo public. Never deploy. If `gh` is not authenticated, finish the local release and say so under To publish.

Log the version, the artifact, and what was and was not published with `decision-log`. If logging dirties the tree, commit and move the tag.

Sources: superpowers `finishing-a-development-branch` (verify before integrating, never ship red); pstack `show-me-your-work` (Attention section, cold review of the trail), `technical-writing`, `unslop`.
