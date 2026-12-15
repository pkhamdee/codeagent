# Conductor: the less common paths

Read from `factory/SKILL.md` when one of these comes up. Section numbers refer to that file; `F`, `P`, `<clone>`, `<repo>` mean what they mean there, and its rules (the lock, `attempt.sh`, the 🤖 marker, checkpoints) all apply.

## When QA fails

`promote.sh ... qa` printed `FAILED qa`. First `bash $F/attempt.sh <clone> qa:<X.Y.Z>` counts the failed candidate; `EXHAUSTED` stops the line. Otherwise **triage first**: start a stage-runner with the `diagnose` skill, no branch, whose prompt gives the promote output and asks for one line in its hand-back: `CLASS product|deployment|environment` with the evidence. Then:
   - **product** (the app misbehaves in QA): you file the issue yourself, so nothing depends on a runner remembering: `gh issue create -R <repo> --title "QA: <what failed> in vX.Y.Z-rc.N" --label factory:ticket --label factory:qa --label ready-for-agent --parent <spec#> --body-file <file>`, where the body has `## What to build` (the failure, the exact smoke output, what the brief requires) and `## Acceptance criteria` (`- [ ] a test reproduces the failure and passes`, `- [ ] deploy/smoke.sh passes against QA`). Then the build loop (7) for it, promote dev, verify (9), and a new candidate (step 2). The issue closes when its fix merges.
   - **deployment** (manifests, image, smoke script): rerun the deploy runner on `factory/deploy-<k>` with the output, land, promote dev, new candidate.
   - **environment** (the cluster, the network, an outside service): no code change fixes it. Stop the line and tell the human the evidence; QA keeps the failed candidate.

## Release mode: `/factory release <slug> [version]`

Release what is on `main` now, proven first, without building anything new. Use it after changes landed on `main` outside a full run (a forward-port, a human's own PR).

1. `git -C <clone> fetch --tags`; the last release is `git -C <clone> tag -l 'v*' --sort=-v:refname | grep -vE -- '-rc\.' | head -1`. If `git -C <clone> log --oneline <last>..origin/main` is empty, say there is nothing to release and stop. Otherwise show the human that list in two lines.
2. Promote dev (`promote.sh <clone> dev`). FAILED: the deploy path of section 8.
3. Verify (section 9) on `factory/verify-r<k>`. Not VERIFIED: the filed tickets go through the build loop (7), promote dev, and verify again, as in a full run.
4. Ship (section 10.1), with Carried forward naming the version if the human gave one (`ledger set direction.release "release as v<version>"`), else the ship runner picks it by its versioning rules. Then candidate, QA, and checkpoint 4 (sections 10 and 11), the retro (12).

## Hotfix mode: `/factory hotfix <slug> <X.Y.Z> "<fix>"`

A patch on a release series, built and shipped from `release/<major>.x` without anything new from `main`, and forward-ported to `main` before it ships (the one rule: a fix on a release branch must also land on `main`, or the next release regresses it). `rb=release/<major of X>.x`.

1. **Check.** `origin/<rb>` exists; `X.Y.Z` has a patch number above 0, is not tagged, and is newer than the newest `vX.*` release (`release.sh` refuses otherwise, so read its error rather than guessing). `ledger <clone> set hotfix "<X.Y.Z> <rb>"` and `ledger set direction.hotfix "<the human's words, verbatim>"`.
2. **The issue.** Make sure the label exists (`gh label create factory:hotfix -R <repo> --color b60205 --description "A patch built on a release branch and forward-ported to main" --force`), then file it: `gh issue create -R <repo> --title "Hotfix v<X.Y.Z>: <fix>" --label factory:ticket --label factory:hotfix --label ready-for-agent --body-file <file>`, body with `## What to build` (the human's words, and that this is a patch on `<rb>`) and `## Acceptance criteria` (`- [ ] a test reproduces the defect and passes`, `- [ ] the smallest change that fixes it: no refactor, no feature`).
3. **Build on the release branch.** `bash $F/branch.sh <clone> hotfix/<n>-<slug> <rb>`. Runner with `build-ticket`, the ticket, `Base: <rb>`, and Carried forward. Gate `bash $F/gate.sh build <clone> hotfix/<n>-<slug> <n> <rb>`. Land into the release branch: `land.sh <clone> hotfix/<n>-<slug> "Hotfix v<X.Y.Z>: <fix>" <body> --base <rb>`, body `Part of #<n> (closes on main with the forward-port)`.
4. **Ship notes on the release branch.** `branch.sh <clone> hotfix/ship-<X.Y.Z> <rb>`, runner with `ship-release`, `Base: <rb>`, and Carried forward "patch release v<X.Y.Z> on <rb>". Gate `ship ... <rb>`, land `--base <rb>`.
5. **Forward-port.** `bash $F/forward-port.sh <clone> <major> --closes <n>`. It cherry-picks every release-branch commit `main` lacks and lands them on `main` by pull request (rebase-merged, so `git cherry` recognises each). `CONFLICT`: a runner with `build-ticket` on `forward/release-<major>.x`, Human direction "resolve this cherry-pick conflict so main gets the same fix, keeping main's newer code; then git cherry-pick --continue", then run `forward-port.sh` again. Afterwards `release.sh <clone> unported <major>` prints nothing. Promote dev, since `main` changed.
6. **Patch candidate, QA, production.** `bash $F/release.sh <clone> patch <X.Y.Z>` (refuses while anything is unported) prints `vX.Y.Z-rc.N`, tagged on the release branch's head. Then QA (section 10.3; a failure is triaged as in 10.4, and a product fix goes through steps 2 to 5 again on the same release branch) and checkpoint 4 (section 11), and the retro.
