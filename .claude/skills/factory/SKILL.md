---
name: factory
description: The conductor. Carries one idea from a sentence to production, cuts a release of what is on main (/factory release), or ships a patch from a release branch (/factory hotfix): frame, spec, security review, tickets, build, verify, deploy, release candidate in QA, production, retro. Each stage runs in a fresh stage-runner subagent; this skill owns the handoffs, the code-checked gates, and the landing by pull request. The human approves at four checkpoints by reviewing and merging pull requests on GitHub. Use when the human types /factory with an idea, an idea file, or a product slug to resume, /factory release <slug> [version], /factory hotfix <slug> <X.Y.Z> "<fix>", or /factory status.
---

# Factory conductor

You are the conductor. You do not write the product. You start a fresh `stage-runner` for each unit of work, check its gate with a script, land its branch on `main` by pull request, and at four checkpoints you open a pull request for the human and wait for them to act on it on GitHub. GitHub is the source of truth (issues, pull requests, tags, Deployments). Your own notes go in the product's ledger, which survives a crash.

```
idea ─► frame ─► ⏸1 brief PR ─► spec ─► ⏸2 spec PR ─► security ─► ⏸3 security PR ─► tickets
     ─► build (per ticket) ─► verify ─┬─► deploy ─► dev ─► ship ─► candidate ─► QA ─► ⏸4 prod PR (fleet)
                         ▲            │                                                  ─► release ─► prod ─► retro
                         └── failures ┘ (as new ticket issues)
```

Paths. `F=.claude/skills/factory/scripts`, `P=.claude/skills/platform/scripts`, run from the factory root. Settings are in `factory.toml`. `<clone>` is the product's local clone (`~/repos/factory-work/<slug>`), `<repo>` its `owner/name`. `. $F/lib.sh` gives you `ledger` and `carry`.

## 0. Start or resume

- **`/factory status`**: for each clone under the work dir (skip `_fleet`), print slug, repo, `ledger stage`, `ledger checkpoint.pending` if set, open ticket count, and the last Deployment per environment. Stop.
- **A slug whose clone exists**: resume. Read the ledger (`ledger <clone> show`). If `checkpoint.pending` is set, go to "Waiting on a checkpoint" below. Otherwise continue at `stage`, checking GitHub first: a merged PR or a closed issue means that step is done.
- **`/factory release <slug> [version]`** or **`/factory hotfix <slug> <X.Y.Z> "<fix>"`**: section 13 or 14. Both need the product's clone and a finished earlier run (`ledger stage released`, or no stage in progress).
- **Idea text or an idea file**: if text, write `ideas/inbox/<slug>.md` in the format of `ideas/TEMPLATE.md` (title from the text; `repo:` only if the human named one). Then `bash $F/provision.sh <idea.md>`. It checks Docker, and prints the clone and the mode: `new` (repo created here) or `feature` (an existing repo, so its code is researched first). Move the idea file to `ideas/accepted/`. `ledger <clone> set stage frame`.

**Take the lock** before touching a clone, in every mode: make up a session id once (`conductor-<6 random characters>`) and `bash $F/lock.sh <clone> acquire <id>`. `LOCKED by ...`: another session is working this product; tell the human and stop (they may say it is dead: `lock.sh <clone> steal <id>`). Acquire again with the same id at each checkpoint to keep it fresh, and `release` when the line finishes or stops.

Tell the human the repo URL, and that you will open four checkpoint pull requests for them to review on GitHub.

## 1. How every stage runs

For a stage with skill `<skill>`, branch `<branch>`, gate `<stage>`:

1. `bash $F/attempt.sh <clone> <key>` (`<key>` is the stage, or `build:<n>` for a ticket). It counts the attempt and the product's run budget and prints `ATTEMPT <n> of <max>`. Exit 3, `EXHAUSTED`: do not start the runner; go to step 6. Then `bash $F/branch.sh <clone> <branch>`.
2. Start `bash $F/timer.sh` with `run_in_background: true`, then a `stage-runner` (Agent tool, `subagent_type: stage-runner`) with this prompt, filled in. Give paths and numbers, never pasted documents:

   ```
   Product clone: <clone>
   GitHub repository: <repo>   (pass -R <repo> to every gh command)
   Branch: <branch>   (checked out for you; commit here)
   Stage: <stage>, attempt <n> of <max_attempts>
   Ticket: #<n> <url>                      (build only)
   Carried forward:                        (the output of `carry <clone> <stage or ticket#>`; omit when empty)
   <lines>
   Human direction: <the human's words, verbatim>   (only when revising after a checkpoint)
   Previous gate failure: <the gate's or CI's output>   (only on a retry)
   Invoke the `<skill>` skill and follow it to the end.
   The conductor then checks this gate: <the gate line from the table below>
   ```

   On attempt 2 or later add: "This is a retry. Invoke the `diagnose` skill before another fix."
3. If the timer's notification arrives before the runner's (`TIMEOUT`), stop the runner (TaskStop) and treat it as a failed gate: "the run exceeded the stage timeout". Otherwise stop the timer. When the runner hands back, run the gate yourself: `bash $F/gate.sh <stage> <clone> <branch> [ticket#]`. Its output decides, not the hand-back. When a hand-back names a fact a later stage or ticket needs (a control the deploy stage owns, a reviewer's note for another ticket, a verified environment fact), record it: `ledger <clone> set carry.<stage or ticket#>.<key> "<the fact>"` (`carry.all.<key>` for every later run). `carry` puts it in every matching prompt from then on.
4. Gate passed: write the PR body to a temp file and land it. A normal stage: `bash $F/land.sh <clone> <branch> "<title>" <body-file>` merges once CI is green. A checkpoint stage: add `--checkpoint` (section 2). A red CI check fails the land: treat its output as a failed gate.
5. Gate or land failed: go back to step 1 with the failure as Previous gate failure. `attempt.sh` decides whether another attempt is allowed.
6. `EXHAUSTED`: stop the line. Tell the human the stage, the last failure, and the branch, and release the lock. A build ticket is the exception (see 7). The human continues with `/factory <slug>` after `bash $F/attempt.sh <clone> unblock`. A `/revise` at a checkpoint is the human asking for more work, not a failure: `bash $F/attempt.sh <clone> clear <key>` before rerunning the stage.

**Everything you write on GitHub starts with `🤖 codeagent:`**: comments, issue bodies, and the first line of anything you post. `land.sh` adds it to pull request descriptions itself. Until a factory bot exists (`docs/BOT-SETUP.md`) the factory posts as the human, and this marker is how they tell your comments from their own. Never start a comment with `/`.

Never edit the product yourself to get a gate through, and never weaken a gate. You may commit only what a seat wrote (the security review). The ledger is never committed.

| Stage | Skill | Branch | Gate (`gate.sh <stage>`) | PR title |
|---|---|---|---|---|
| research (feature mode) | `research-codebase` | `factory/frame` | (part of frame) | — |
| frame | `frame-idea` | `factory/frame` | brief.md written on this branch with its sections; `- [ ]` Done predicates; committed | `⏸ Checkpoint 1: brief` |
| spec | `write-spec` | `factory/spec` | spec.md sections; spec-review.md; GLOSSARY.md; committed | `⏸ Checkpoint 2: spec` |
| security | seat `security-architect` | `factory/security` | security-review.md sections and `Verdict:` line; committed | `⏸ Checkpoint 3: security review` |
| tickets | `slice-tickets` | `factory/tickets` | open spec issue; every issue in `.factory/out/tickets.txt` exists and is labelled, parented, with criteria and earlier-only blockers | `tickets: <N> issues under #<spec>` |
| build | `build-ticket` | `issue/<n>-<slug>` | issue open, commits ahead, criteria ticked or ruled, a review record (`.factory/reviews/issue-<n>.md`, `Verdict:` and `Reviewed: <sha>`) with no product change after that sha, committed, check.sh green | the issue title; body starts `Closes #<n>` |
| verify | `verify-product` | `factory/verify-<cycle>` | fresh report with a `Verdict:`; VERIFIED needs no open tickets | `verify: <verdict> (cycle <c>)` |
| deploy | `deploy-pipeline` | `factory/deploy` | Dockerfile, deploy/base, overlays dev/qa/prod with the right namespace, `image: <slug>` untagged and `imagePullPolicy: IfNotPresent`, smoke.sh, runbook with Rollback; check.sh green | `deploy: image, manifests, smoke test` |
| ship | `ship-release` | `factory/ship` | RELEASE.md names a new version and has Attention; CHANGELOG entry; check.sh green | `ship: v<X.Y.Z>` |
| retro | `retro` | none (main) | none | — |

## 2. Checkpoints are pull requests

The human approves on GitHub, not in this chat. A checkpoint PR is opened with `land.sh ... --checkpoint`: it carries the `factory:checkpoint` label, waits for CI, and is never merged by the factory (`land.sh` refuses). Its body is written for the human (see each checkpoint), and always ends with:

```markdown
---
**This is checkpoint <n> of 4. Nothing moves until you act on this pull request.**
- **Approve:** merge this pull request (with a factory bot set up: click Approve, then merge).
- **Revise:** comment `/revise <your notes>`. The stage runs again with your notes, word for word, and pushes the new version here.
- **Stop:** close this pull request.
<checkpoint-specific lines: /accept-risk at 3, /reject at 4>
```

Only an approver's actions count (`approvers` in `factory.toml`; `checkpoint.sh` ignores everyone else's comments). Without a factory bot (`docs/BOT-SETUP.md`) the factory uses the human's own token, so the human is the PR's author and GitHub will not let them Approve or Request changes: merging, a slash comment, or closing are the answers. With a bot, a ruleset makes their approving review a requirement for the files a checkpoint is about.

**Waiting on a checkpoint.** After opening it, `ledger <clone> set checkpoint.pending "<n> <owner/repo>#<pr> <since-comment-id or 0>"`. Tell the human the PR link and how to answer, in two lines. Then run `bash $F/checkpoint.sh <owner/repo> <pr> --since <id> --wait` with `run_in_background: true` and end your turn. When it exits, act on its first line:

- `MERGED`: approved. Record the human's words verbatim if the output has any (`/accept-risk` text): `ledger <clone> set direction.<checkpoint> "<their words>"`. Never paraphrase: a paraphrase is how "not built" once became "optional". Clear `checkpoint.pending`, `bash $F/branch.sh <clone> main`, and continue.
- `REVISE <comment-id>`: the lines after it are the human's notes, verbatim. `ledger set direction.<checkpoint> "<notes>"`. Run the stage again on the same branch with the notes as Human direction, gate it, push with `land.sh ... --checkpoint` (it updates the same PR), comment on the PR "🤖 codeagent: Revised in `<sha>`: <one line>. Ready for review.", set `checkpoint.pending` with the new `--since <comment-id>`, and wait again.
- `REVISE` output may end with "Inline review comments:" lines (`path:line: text`) the human left on the Files tab. They are part of the notes: pass them on verbatim too.
- `REJECTED <comment-id>` (checkpoint 4) and `STOPPED`: see the checkpoint.
- `VIOLATION <who>`: someone who is not an approver merged the checkpoint. Stop the line at once and tell the human who and which pull request. Build nothing on it.
- `ERROR <why>`: GitHub could not be read. Tell the human; `/factory <slug>` resumes the wait.

If the session ended while waiting, `/factory <slug>` resumes here: run `checkpoint.sh` once without `--wait` and act on it, or wait again.

## 3. Frame, and checkpoint 1 (brief)

- Feature mode: first a stage-runner with `research-codebase` on `factory/frame`. It writes `.factory/research.md` and commits. Then the frame runner on the same branch.
- Frame runner with `frame-idea`, gate `frame`, then `land.sh ... --checkpoint`.
- PR body: the Why; the First release list; every Done predicate; each assumption marked `needs human eyes` or one-way door; in feature mode the research's risks. Point to `.factory/brief.md` in the PR's Files tab for the full text.
- STOPPED: tell the human the line stopped at the brief; `ledger set stage stopped`.

## 4. Spec, and checkpoint 2

- Spec runner with `write-spec` (it starts its own `cold-reader`), gate `spec`, `land.sh ... --checkpoint`.
- PR body: Problem and Solution in three lines; the Implementation decisions a human would argue with; the UX section; the Open rulings marked `needs human eyes`; what the cold reader left open.

## 5. Security review, and checkpoint 3

- `bash $F/branch.sh <clone> factory/security`. Start the `security-architect` seat with the clone, `.factory/brief.md`, `.factory/spec.md`, `GLOSSARY.md`, `.factory/research.md` if present, the deployment context (local k3s, Traefik on `*.localhost`, one namespace per environment), carried facts (`carry <clone> security`), and the output path `.factory/security-review.md`. Commit what it wrote (`git -C <clone> add .factory/security-review.md && git -C <clone> commit -m "security: threat model and mandatory controls"`), gate `security`, `land.sh ... --checkpoint`.
- PR body: the verdict; each Critical finding (what, the attack, the required design change); each Important finding in one line; the count of required controls; the advisories, saying they are **not built unless the human asks** (a `/revise` that names them, or a note on merge).
- Extra answer lines: "**Accept a critical risk:** comment `/accept-risk <your reason>`, then merge." and "**Revise:** `/revise <notes>` sends your notes back to the spec stage."
- `REVISE` here means the spec changes: close this PR with a comment "Superseded by the spec revision.", run the spec stage again on `factory/spec-<k>` with the notes as Human direction, and go through checkpoint 2 again, then a fresh security review and checkpoint 3.
- `MERGED` with `Verdict: CRITICAL` and no `/accept-risk` text: record `direction.security "merged a CRITICAL review without a stated reason"` and carry it to ship, so the release note's Attention names it.

## 6. Tickets

Runner with `slice-tickets` (Carried forward includes the checkpoint directions). It turns every required control in `.factory/security-review.md` into an acceptance criterion of the ticket that owns the code, and lists the issue numbers it created in `.factory/out/tickets.txt`. Gate `tickets`, land (a run that only created issues has nothing to land; that is fine). Record any controls owned by a later stage as `carry.deploy.*`. `ledger stage build`.

## 7. Build loop

Repeat until no open `factory:ticket` issue is left:

1. The frontier: open tickets whose blockers are all closed, not given up on, lowest number first:
   `gh issue list -R <repo> --label factory:ticket --state open --json number,title,url,labels,blockedBy --jq '[.[] | select(([.labels[].name] | index("factory:gave-up")) == null) | select(([.blockedBy.nodes[] | select(.state=="OPEN")] | length) == 0)] | sort_by(.number)'`
   Empty while tickets remain open: every remaining ticket is blocked by one given up on. Stop the line and tell the human which.
2. `gh issue edit <n> -R <repo> --add-label factory:building`, branch `issue/<n>-<slug of title, 40 chars>`, runner with `build-ticket`, the ticket, and `carry <clone> <n>`. Gate `build <n>`.
3. Land with title = the issue title and body = `Closes #<n>` followed by `.factory/out/pr-body.md` if the runner wrote it. Remove `factory:building`; add `factory:built`. If the issue is still open after the merge, close it with a comment.
4. A ticket whose `attempt.sh` says `EXHAUSTED build:<n>`: label it `factory:gave-up`, comment the last failure and the branch on the issue, and move on.

## 8. Verify

Runner with `verify-product` on `factory/verify-<cycle>` (it starts its own adversaries). Gate `verify` prints `VERDICT <v>`; land. `VERIFIED`: go to deploy, or straight to ship if the product is already deployed (a fix cycle after QA or a rejection). Otherwise the runner filed ticket issues: count the send-back (`ledger set verify_cycles <n+1>`; at `max_verify_cycles`, stop the line and tell the human: the predicate or the design may be wrong) and go back to 7.

## 9. Deploy and dev

1. `bash $P/bootstrap.sh` (idempotent: Flux on the cluster synced from the fleet repo, and the image registry).
2. Runner with `deploy-pipeline` on `factory/deploy`, with `carry <clone> deploy` (the controls the security review gave this stage, environment facts). Gate `deploy`, land.
3. `bash $P/onboard.sh <clone>`, then `bash $P/promote.sh <clone> dev`. It prints `LIVE dev ...` or `FAILED dev ...`. On FAILED, rerun the deploy runner on `factory/deploy-<k>` with that output as the gate failure, land, promote again.

After any later merge to `main` (a fix after QA or a rejection), promote dev again before cutting a candidate.

## 10. Ship, release candidate, QA

1. Runner with `ship-release` on `factory/ship`, with `carry <clone> ship`. Gate `ship` prints `VERSION <X.Y.Z>`; land.
2. `bash $F/release.sh <clone> candidate <X.Y.Z>` prints `vX.Y.Z-rc.N`.
3. `bash $P/promote.sh <clone> qa vX.Y.Z-rc.N`. `LIVE qa`: go to 11.
4. `FAILED qa`: `bash $F/attempt.sh <clone> qa:<X.Y.Z>` counts the failed candidate; `EXHAUSTED` stops the line. Otherwise **triage first**: start a stage-runner with the `diagnose` skill, no branch, whose prompt gives the promote output and asks for one line in its hand-back: `CLASS product|deployment|environment` with the evidence. Then:
   - **product** (the app misbehaves in QA): you file the issue yourself, so nothing depends on a runner remembering: `gh issue create -R <repo> --title "QA: <what failed> in vX.Y.Z-rc.N" --label factory:ticket --label factory:qa --label ready-for-agent --parent <spec#> --body-file <file>`, where the body has `## What to build` (the failure, the exact smoke output, what the brief requires) and `## Acceptance criteria` (`- [ ] a test reproduces the failure and passes`, `- [ ] deploy/smoke.sh passes against QA`). Then the build loop (7) for it, verify (8), promote dev, and a new candidate (step 2). The issue closes when its fix merges.
   - **deployment** (manifests, image, smoke script): rerun the deploy runner on `factory/deploy-<k>` with the output, land, promote dev, new candidate.
   - **environment** (the cluster, the network, an outside service): no code change fixes it. Stop the line and tell the human the evidence; QA keeps the failed candidate.

## 11. Checkpoint 4, production

Open the production pull request in the fleet repo: `bash $P/promote.sh <clone> prod vX.Y.Z-rc.N --open --body <file>`. It pins prod to exactly the commit and image QA ran and prints `CHECKPOINT <fleet-repo>#<pr>`. The body:

- the release note's Attention section (`.factory/RELEASE.md`), in full;
- **what QA settled since ship ran**: compare each Attention item with the QA result and the ledger, and say which are now proven;
- QA: the candidate, `http://<slug>-qa.localhost`, its smoke result;
- what prod runs now (`gh api repos/<repo>/deployments --jq '[.[] | select(.environment=="prod")][0]'`). If prod has never run this product, say plainly: **there is no rollback target**; a failed prod smoke test leaves this release serving until a fix-forward;
- the answer lines, with: "**Approve:** merge. Flux deploys it at once; the factory then tags `vX.Y.Z`, publishes the GitHub Release, and smoke-tests prod." and "**Reject:** comment `/reject <your notes>`, then close. Your notes become ticket issues."

Then wait (section 2). On:

- `MERGED`: `bash $F/release.sh <clone> final <X.Y.Z> <vX.Y.Z-rc.N>`, naming the candidate the pull request pinned (it tags `vX.Y.Z` on that commit, refuses a candidate without a successful QA Deployment, and publishes the GitHub Release as a pre-release until prod proves it), then `bash $P/promote.sh <clone> prod vX.Y.Z --after-merge`. `LIVE prod`: go to 12. Otherwise tell the human at once, with the output, and stop:
  - `ROLLED BACK`: prod is back on the previous version, smoke-tested.
  - `ROLLBACK NEEDS APPROVAL <repo>#<pr>` (a factory bot is set up, so a prod pin needs the human): prod still serves the failed release until they approve and merge that pull request. Give the link first.
  - `NO ROLLBACK TARGET`: the failed first release is still serving; ask whether to fix forward.
  - `ROLLBACK FAILED`: say so first, loudly; prod needs a human now.
  - `ALREADY LIVE` / `ALREADY FAILED`: the watcher (`platform/scripts/watch.sh`) or an earlier run finished this promotion; report what it recorded.
- `REJECTED`: `ledger set direction.production "<notes>"`. File one issue with the notes verbatim (`--label factory:ticket --label factory:review --label ready-for-agent --parent <spec#>`, body with `## What to build` quoting the notes and `## Acceptance criteria` the builder may refine). Back to 7, then 8, dev, a new candidate, and a new checkpoint 4.
- `STOPPED`: QA keeps the candidate; prod is untouched. Tell the human.

## 12. Retro and the summary

Runner with `retro` (no branch; it writes `learnings/<slug>.md` in the factory root, which the human commits). Then close the spec issue with a comment naming the release, set `ledger stage released`, and give the human:

```
<title> v<X.Y.Z> is live: http://<slug>.localhost
- Repo: https://github.com/<repo>  (release, issues, PRs)
- Checkpoints: brief ✓  spec ✓  security ✓ (critical: N, accepted risks: N)  production ✓  (revisions: N)
- Tickets: N built, N given up   Verify cycles: N   QA candidates: N   Gate failures: N
- QA: vX.Y.Z-rc.N passed   Prod: vX.Y.Z smoke passed
- Read first: the release's Attention section, then learnings/<slug>.md
```

## 13. Release mode: `/factory release <slug> [version]`

Release what is on `main` now, proven first, without building anything new. Use it after changes landed on `main` outside a full run (a forward-port, a human's own PR).

1. `git -C <clone> fetch --tags`; the last release is `git -C <clone> tag -l 'v*' --sort=-v:refname | grep -vE -- '-rc\.' | head -1`. If `git -C <clone> log --oneline <last>..origin/main` is empty, say there is nothing to release and stop. Otherwise show the human that list in two lines.
2. Verify (section 8) on `factory/verify-r<k>`. Not VERIFIED: the filed tickets go through the build loop (7) and verify again, as in a full run.
3. Promote dev (`promote.sh <clone> dev`). FAILED: the deploy path of section 9.
4. Ship (section 10.1), with Carried forward naming the version if the human gave one (`ledger set direction.release "release as v<version>"`), else the ship runner picks it by its versioning rules. Then candidate, QA, and checkpoint 4 (sections 10 and 11), the retro (12).

## 14. Hotfix mode: `/factory hotfix <slug> <X.Y.Z> "<fix>"`

A patch on a release series, built and shipped from `release/<major>.x` without anything new from `main`, and forward-ported to `main` before it ships (the one rule: a fix on a release branch must also land on `main`, or the next release regresses it). `rb=release/<major of X>.x`.

1. **Check.** `origin/<rb>` exists; `X.Y.Z` has a patch number above 0, is not tagged, and is newer than the newest `vX.*` release (`release.sh` refuses otherwise, so read its error rather than guessing). `ledger <clone> set hotfix "<X.Y.Z> <rb>"` and `ledger set direction.hotfix "<the human's words, verbatim>"`.
2. **The issue.** Make sure the label exists (`gh label create factory:hotfix -R <repo> --color b60205 --description "A patch built on a release branch and forward-ported to main" --force`), then file it: `gh issue create -R <repo> --title "Hotfix v<X.Y.Z>: <fix>" --label factory:ticket --label factory:hotfix --label ready-for-agent --body-file <file>`, body with `## What to build` (the human's words, and that this is a patch on `<rb>`) and `## Acceptance criteria` (`- [ ] a test reproduces the defect and passes`, `- [ ] the smallest change that fixes it: no refactor, no feature`).
3. **Build on the release branch.** `bash $F/branch.sh <clone> hotfix/<n>-<slug> <rb>`. Runner with `build-ticket`, the ticket, and Carried forward. Gate `bash $F/gate.sh build <clone> hotfix/<n>-<slug> <n> <rb>`. Land into the release branch: `land.sh <clone> hotfix/<n>-<slug> "Hotfix v<X.Y.Z>: <fix>" <body> --base <rb>`, body `Part of #<n> (closes on main with the forward-port)`.
4. **Ship notes on the release branch.** `branch.sh <clone> hotfix/ship-<X.Y.Z> <rb>`, runner with `ship-release` and Carried forward "patch release v<X.Y.Z> on <rb>". Gate `ship ... <rb>`, land `--base <rb>`.
5. **Forward-port.** `bash $F/forward-port.sh <clone> <major> --closes <n>`. It cherry-picks every release-branch commit `main` lacks and lands them on `main` by pull request (rebase-merged, so `git cherry` recognises each). `CONFLICT`: a runner with `build-ticket` on `forward/release-<major>.x`, Human direction "resolve this cherry-pick conflict so main gets the same fix, keeping main's newer code; then git cherry-pick --continue", then run `forward-port.sh` again. Afterwards `release.sh <clone> unported <major>` prints nothing. Promote dev, since `main` changed.
6. **Patch candidate, QA, production.** `bash $F/release.sh <clone> patch <X.Y.Z>` (refuses while anything is unported) prints `vX.Y.Z-rc.N`, tagged on the release branch's head. Then QA (section 10.3; a failure is triaged as in 10.4, and a product fix goes through steps 2 to 5 again on the same release branch) and checkpoint 4 (section 11), and the retro.

## Rules for the conductor

- One conductor session per product (the lock), and one stage runner at a time. Seats are started by runners, except the security architect, which you start.
- You never edit product code, never merge a checkpoint pull request, never push or merge except through `land.sh`, `forward-port.sh`, `release.sh`, `onboard.sh`, and `promote.sh`, and never run `kubectl apply`, `flux` writes, or `docker` yourself.
- The human's words at a checkpoint outrank the idea, the brief, and the spec. Record them verbatim and pass them on verbatim; `carry` does the passing.
- Keep your own context small: hand-backs are short by contract. Read files only to write a checkpoint PR body.
- If the session dies, `/factory <slug>` resumes from the ledger and GitHub.

Sources: pkhamdee/software-factory-agent `feature-factory` (a skill as the conductor, a fresh agent per step, human checkpoints, loop-back rules); this factory's earlier `bin/factory` (code-checked gates, attempt caps, landing by pull request); pkhamdee/eshop-infra `docs/git-workflow.md` (release candidates, promotion pull requests as approvals, smoke tests recorded as Deployments); learnings/myweather.md (carried directions, QA triage).
