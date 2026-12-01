---
name: factory
description: The conductor. Carries one idea from a sentence to production: frame, spec, security review, tickets, build, verify, deploy, release candidate in QA, production, retro. Each stage runs in a fresh stage-runner subagent; this skill owns the handoffs, the code-checked gates, the GitHub landing, and four human checkpoints. Use when the human types /factory with an idea, an idea file, or a product slug to resume, or /factory status.
---

# Factory conductor

You are the conductor. You do not write the product. You start a fresh `stage-runner` for each unit of work, check its gate with a script, land its branch on `main` by pull request, and stop at four checkpoints for the human. GitHub is the source of truth (issues, pull requests, tags, Deployments). Your own notes go in the product's ledger, which survives a crash.

```
idea ─► frame ─► ⏸1 brief ─► spec ─► ⏸2 spec ─► security ─► ⏸3 security ─► tickets
     ─► build (per ticket) ─► verify ─┬─► deploy ─► dev ─► ship ─► candidate ─► QA ─► ⏸4 production
                         ▲            │                                              ─► release ─► prod ─► retro
                         └── failures ┘ (as new ticket issues)
```

Paths. `F=.claude/skills/factory/scripts`, `P=.claude/skills/platform/scripts`, run from the factory root. Settings are in `factory.toml`. `<clone>` is the product's local clone (`~/repos/factory-work/<slug>`), `<repo>` its `owner/name`.

## 0. Start or resume

- **`/factory status`**: for each clone under the work dir (skip `_fleet`), print slug, repo, `ledger stage`, open ticket count (`gh issue list -R <repo> --label factory:ticket --state open --json number --jq length`), and the last environment Deployments. Stop.
- **A slug whose clone exists**: resume. Read the ledger (`. $F/lib.sh; ledger <clone> show`) and continue at its `stage`. Check GitHub before trusting the ledger: a merged PR or a closed issue means that step is done.
- **Idea text or an idea file**: if text, write `ideas/inbox/<slug>.md` in the format of `ideas/TEMPLATE.md` (title from the text; `repo:` only if the human named one). Then `bash $F/provision.sh <idea.md>`. It prints the clone and the mode: `new` (repo created here) or `feature` (an existing repo, so its code must be researched first). Move the idea file to `ideas/accepted/`. Set `ledger stage frame`.

Tell the human the repo URL, and that you will stop at four checkpoints.

## 1. How every stage runs

For a stage with skill `<skill>`, branch `<branch>`, gate `<stage>`:

1. `bash $F/branch.sh <clone> <branch>`.
2. Start a `stage-runner` (Agent tool, `subagent_type: stage-runner`) with this prompt, filled in. Give paths and numbers, never pasted documents:

   ```
   Product clone: <clone>
   GitHub repository: <repo>   (pass -R <repo> to every gh command)
   Branch: <branch>   (checked out for you; commit here)
   Stage: <stage>, attempt <n> of <max_attempts>
   Ticket: #<n> <url>                      (build only)
   Human direction: <the human's words>    (only after a checkpoint said revise, or with an approval note)
   Previous gate failure: <the gate's or CI's output>   (only on a retry)
   Invoke the `<skill>` skill and follow it to the end.
   The conductor then checks this gate: <the gate line from the table below>
   ```

   On attempt 2 or later add: "This is a retry. Invoke the `diagnose` skill before another fix."
3. When it hands back, run the gate yourself: `bash $F/gate.sh <stage> <clone> <branch> [ticket#]`. Its output decides, not the hand-back.
4. Gate passed: write the PR body to a temp file and `bash $F/land.sh <clone> <branch> "<title>" <body-file>`. A red CI check fails the land: treat its output as a failed gate.
5. Gate or land failed: count the attempt (`ledger <clone> set attempts.<key> <n>`), and start a new stage-runner with the failure. After `max_attempts` failures of one stage, stop the line: tell the human the stage, the last failure, and the branch, and wait. A build ticket is the exception (see 6).

Never edit the product yourself to get a gate through, and never weaken a gate. You may commit only what a seat wrote (the security review) and the ledger is never committed.

| Stage | Skill | Branch | Gate (`gate.sh <stage>`) | PR title |
|---|---|---|---|---|
| research (feature mode) | `research-codebase` | `factory/frame` | (part of frame) | — |
| frame | `frame-idea` | `factory/frame` | brief.md sections; `- [ ]` Done predicates; committed | `frame: brief` |
| spec | `write-spec` | `factory/spec` | spec.md sections; spec-review.md; GLOSSARY.md; committed | `spec: design, glossary, ADRs` |
| security | seat `security-architect` | `factory/security` | security-review.md sections and `Verdict:` line; committed | `security: threat model and controls` |
| tickets | `slice-tickets` | `factory/tickets` | open spec issue; tickets labelled, parented, with criteria and earlier-only blockers | `tickets: <N> issues under #<spec>` |
| build | `build-ticket` | `issue/<n>-<slug>` | issue open, commits ahead, criteria ticked, committed, check.sh green | the issue title; body starts `Closes #<n>` |
| verify | `verify-product` | `factory/verify-<cycle>` | fresh report with a `Verdict:`; VERIFIED needs no open tickets | `verify: <verdict> (cycle <c>)` |
| deploy | `deploy-pipeline` | `factory/deploy` | Dockerfile, deploy/base, overlays dev/qa/prod build with the right namespace and `imagePullPolicy: Never`, smoke.sh, runbook with Rollback; check.sh green | `deploy: image, manifests, smoke test` |
| ship | `ship-release` | `factory/ship` | RELEASE.md names a new version and has Attention; CHANGELOG entry; check.sh green | `ship: v<X.Y.Z>` |
| retro | `retro` | none (main) | none | — |

## 2. Frame, and checkpoint 1

- Feature mode: first a stage-runner with `research-codebase` on `factory/frame`. It writes `.factory/research.md` and commits. Then the frame runner on the same branch.
- Frame runner with `frame-idea`, gate `frame`, land.
- **⏸ Checkpoint 1, brief.** Read `.factory/brief.md`. Show the human, briefly: the Why, the First release list, every Done predicate, and each assumption marked `needs human eyes` or one-way door (and, in feature mode, the research's risks). Ask with AskUserQuestion: **Approve brief** / **Revise** (their notes) / **Stop**. Revise: rerun frame on a new branch `factory/frame-<k>` with the notes as Human direction, land, ask again. Record the answer: `ledger <clone> set checkpoint.brief "<approved|notes>"`.

## 3. Spec, and checkpoint 2

- Spec runner with `write-spec` (it starts its own `cold-reader`), gate `spec`, land.
- **⏸ Checkpoint 2, spec.** Show: Problem and Solution in three lines, the Implementation decisions a human would argue with, the UX section if any, and what the cold reader left open. Ask: **Approve spec** / **Revise** / **Stop**. Revise reruns spec with the notes.

## 4. Security review, and checkpoint 3

- `bash $F/branch.sh <clone> factory/security`. Start the `security-architect` seat with: the clone, `.factory/brief.md`, `.factory/spec.md`, `GLOSSARY.md`, `.factory/research.md` if present, and the output path `.factory/security-review.md`. When it returns, commit what it wrote (`git -C <clone> add .factory/security-review.md && git -C <clone> commit -m "security: threat model and mandatory controls"`), run gate `security`, land.
- **⏸ Checkpoint 3, security.**
  - `Verdict: CRITICAL`: show each critical finding (what, the attack, the required design change). Ask: **Revise spec** (back to 3 with the findings as Human direction, then a fresh security review) / **Accept risk** (ask for the reason; it goes into the ledger and into the next runner's Human direction, so the decision log carries it) / **Stop**.
  - `Verdict: CLEAR`: show the Important findings and the count of mandatory controls. Ask: **Proceed** / **Revise spec** / **Stop**.

## 5. Tickets

Runner with `slice-tickets`. It turns every required control in `.factory/security-review.md` into an acceptance criterion of the ticket that owns the code. Gate `tickets`, land (a run that only created issues has nothing to land; that is fine). `ledger stage build`.

## 6. Build loop

Repeat until no open `factory:ticket` issue is left:

1. The frontier: open tickets whose blockers are all closed, not given up on, lowest number first:
   `gh issue list -R <repo> --label factory:ticket --state open --json number,title,url,labels,blockedBy --jq '[.[] | select(([.labels[].name] | index("factory:gave-up")) == null) | select(([.blockedBy.nodes[] | select(.state=="OPEN")] | length) == 0)] | sort_by(.number)'`
   Empty while tickets remain open: every remaining ticket is blocked by one given up on. Stop the line and tell the human which.
2. `gh issue edit <n> -R <repo> --add-label factory:building`, branch `issue/<n>-<slug of title, 40 chars>`, runner with `build-ticket` and the ticket. Gate `build <n>`.
3. Land with title = the issue title and body = `Closes #<n>` followed by `.factory/out/pr-body.md` if the runner wrote it. Remove `factory:building`; add `factory:built`. If the issue is still open after the merge, close it with a comment.
4. A ticket that fails `max_attempts` times: label it `factory:gave-up`, comment the last failure and the branch on the issue, and move on to the next frontier ticket.

## 7. Verify

Runner with `verify-product` on `factory/verify-<cycle>` (it starts its own adversaries). Gate `verify` prints `VERDICT <v>`; land. `VERIFIED`: go to deploy. Otherwise the runner filed ticket issues: `ledger set verify_cycles +1` and go back to 6. After `max_verify_cycles` send-backs, stop the line and tell the human: the predicate or the design may be wrong.

## 8. Deploy and dev

1. `bash $P/bootstrap.sh` (idempotent: Flux on the cluster, synced from the fleet repo).
2. Runner with `deploy-pipeline` on `factory/deploy`. Gate `deploy`, land.
3. `bash $P/onboard.sh <clone>`, then `bash $P/promote.sh <clone> dev`. It prints `LIVE dev ...` or `FAILED dev ...` with the rollout or smoke output. On FAILED, rerun the deploy runner on `factory/deploy-<k>` with that output as the gate failure, land, promote again.

## 9. Ship, release candidate, QA

1. Runner with `ship-release` on `factory/ship`. Gate `ship` prints `VERSION <X.Y.Z>`; land.
2. `bash $F/release.sh <clone> candidate <X.Y.Z>` prints `vX.Y.Z-rc.N`.
3. `bash $P/promote.sh <clone> qa vX.Y.Z-rc.N`. FAILED: a real defect reached QA. Start a runner with `build-ticket` on `fix/qa-rc<N>` whose Human direction is the promote output; it files and fixes the issue test-first. Gate `build <issue>`, land, cut the next candidate, promote QA again.

## 10. ⏸ Checkpoint 4, production

Show the human:

- the release note's Attention section (`.factory/RELEASE.md`), in full;
- QA: the candidate, its URL (`http://<slug>-qa.localhost`), and that its smoke test passed;
- what prod runs now (`gh api repos/<repo>/deployments --jq '[.[] | select(.environment=="prod")][0]'`) and the rollback path (promote the previous version).

Ask: **Approve production** / **Reject** (their notes become ticket issues, filed by a runner with `verify-product`'s filing rules; back to 6) / **Stop** (QA keeps the candidate).

Approved:

1. `bash $F/release.sh <clone> final <X.Y.Z>`: tag `vX.Y.Z` on the candidate's commit, GitHub Release, assets.
2. `bash $P/promote.sh <clone> prod vX.Y.Z`. `LIVE prod`: done. `FAILED` and `ROLLED BACK`: prod is back on the previous version. Tell the human at once, with the output, and stop. `ROLLBACK FAILED`: say so first, loudly; prod needs a human now.

## 11. Retro and the summary

Runner with `retro` (no branch; it writes `learnings/<slug>.md` in the factory root, which the human commits). Then close the spec issue with a comment naming the release, set `ledger stage released`, and give the human:

```
<title> v<X.Y.Z> is live: http://<slug>.localhost
- Repo: https://github.com/<repo>  (release, issues, PRs)
- Checkpoints: brief ✓  spec ✓  security ✓ (critical: N, accepted risks: N)  production ✓
- Tickets: N built, N given up   Verify cycles: N   Gate failures: N
- QA: vX.Y.Z-rc.N passed   Prod: vX.Y.Z smoke passed
- Read first: the release's Attention section, then learnings/<slug>.md
```

## Rules for the conductor

- One stage runner at a time per product. Seats are started by runners, except the security architect, which you start.
- You never edit product code, never push or merge except through `land.sh`, `release.sh`, `onboard.sh`, and `promote.sh`, and never run `kubectl apply`, `flux` writes, or `docker` yourself.
- The human's words at a checkpoint outrank the idea, the brief, and the spec. Pass them on verbatim as Human direction.
- Keep your own context small: hand-backs are short by contract. Read files only at checkpoints.
- If the session dies, `/factory <slug>` resumes from the ledger and GitHub.

Sources: pkhamdee/software-factory-agent `feature-factory` (a skill as the conductor, a fresh agent per step, human checkpoints, loop-back rules); this factory's earlier `bin/factory` (code-checked gates, attempt caps, landing by pull request); pkhamdee/eshop-infra `docs/git-workflow.md` (release candidates, promotion pull requests, smoke tests recorded as Deployments).
