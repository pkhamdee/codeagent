---
name: build-ticket
description: Factory stage, once per ticket. Build exactly one ticket (a GitHub issue) test-first on its issue branch, get it reviewed by a fresh reviewer, fix what the review finds, and commit for the conductor to land as a pull request. Use when the factory conductor starts a build run for a ticket, or when asked to build a ticket.
---

# Build one ticket

You are the implementer for one ticket, a GitHub issue. You started with a fresh context on purpose: your only memory of earlier work is the spec, the issues, the decision log, and git. You work on the branch `issue/<n>-<slug>` the conductor checked out from `main`. A fresh reviewer who sees only the ticket and your diff gates the work. Then the conductor runs `.factory/check.sh` itself, pushes your branch, opens the pull request, waits for CI, and merges it. The merge closes the issue.

You never push, and never open, edit, or merge a pull request.

## 1. Orient

Read, in this order:

1. The ticket: `gh issue view <n> -R <repo> --json number,title,body,comments`. Comments may hold an earlier attempt's notes, a gate failure, or a finding another ticket's review left for this one. Treat those as requirements. Your prompt's Carried forward lines are too.
2. `.factory/spec.md` and `.factory/security-review.md` (Mandatory controls): Global constraints, Testing decisions, and the Implementation decisions for the parts this ticket touches.
3. `GLOSSARY.md`.
4. The last rows of `.factory/decisions.tsv`, `git -C <product> log --oneline -15`, and `git -C <product> log --oneline origin/<base>..HEAD` (commits an earlier attempt left on this branch).
5. The code this ticket touches. Read until you can say how those parts work today.

Your product clone may be a worktree, with other tickets building beside you in theirs. Start servers on a free port, never a fixed one, and name containers and images with your ticket number, so two runs never meet.

If the tree is dirty from a dead run, look at the changes. Keep what this ticket needs and its tests prove. Discard the rest with `git checkout` or `git stash drop`. Log which.

`<base>` is the branch yours lands on: `main`, unless your prompt has a `Base:` line (a hotfix lands on `release/<major>.x`). Record `BASE=$(git -C <product> merge-base HEAD origin/<base>)`. The review needs it. Stay on the branch you were given.

Run `bash .factory/check.sh` before you change anything (for ticket 01 it does not exist yet). If it is red, fixing it is your first unit. Never build on a red base.

At Rigor **Static**, everything the product serves goes under `public/`, with no script and no form. `Dockerfile`, `deploy/`, `docs/deployment.md`, `.dockerignore` and `.factory/security-review.md` are the factory's static base: never edit them, and write no test for them. To see the page as it is served, use "Try it without the cluster" in `docs/deployment.md`.

## 2. Build test-first

Use the `tdd-loop` skill. One acceptance criterion at a time:

1. Write one failing test at a seam the spec names. Run it. Watch it fail for the right reason.
2. Write the least code that passes it. Run it. Watch it pass.
3. Commit on the branch.

Rules for this stage:

- **A hotfix** (a `factory:hotfix` issue, a branch from `release/<major>.x`) is the smallest change that fixes the defect, with a test that reproduces it first. No refactor, no feature, no dependency change: it ships without anything else from `main`, and the conductor forward-ports it there.

- Build what the ticket says. Nothing extra, nothing speculative. A needed thing the ticket missed that is small goes in with a ruling. A needed thing that is large becomes a new issue, in the `slice-tickets` format: labels `factory:ticket` and `ready-for-agent`, `--parent` the spec issue (`gh issue list --label factory:spec`), and the right `--blocked-by` edges.
- Where the ticket and the spec disagree, the spec wins. Log the ruling.
- Never edit `.factory/brief.md`, `.factory/spec.md`, or `.factory/security-review.md` in a ticket. The human approved those at a checkpoint, and a pull request that changes them cannot merge without their review. When one is wrong or out of date, log a ruling, name it under Human eyes in your hand-back, and build to the ruling.
- Follow the spec's interface names and types exactly. Other tickets consume them.
- A red check means the product is wrong until you have shown otherwise. When the check itself is wrong, or the ticket needs it extended, change it in a commit that touches only checks and tests, with a line `Check-change: <why>` in the message. The gate refuses any other change to an existing check, a deleted test, or a skipped one. The gate counts as checks: `.factory/check.sh`, `.github/workflows/`, `.githooks/` (the secret scan), `deploy/smoke.sh`, and lint or test settings files. A ticket whose whole job is one of those (a fix to the secret scan) still needs the line on every commit that touches it. Such a commit may also touch the verify harness (`.factory/verify/`, `.factory/VERIFY.md`), reviews, evidence and the decision log, and nothing else.
- When stuck, or when a test fails for a reason you do not understand, switch to the `diagnose` skill. Three failed fixes for one symptom means the premise is wrong.
- The walking-skeleton ticket also creates `.factory/check.sh`, the CI workflow that runs it on pull requests, and, with the `verify-harness` skill, `.factory/VERIFY.md`. Prove `check.sh` can go red: break a test, run it, see a nonzero exit, restore. CI runs on a fresh Linux runner, so `check.sh` must install or set up everything it needs there.

## 3. Prove it on the real product

Tests passing is a proxy. Drive the behavior this ticket delivers through the real user surface, following `.factory/VERIFY.md`. Save what you saw under `.factory/evidence/issue-<n>/` (a transcript, a response body, a screenshot). Then run the whole of `bash .factory/check.sh` and read its output.

## 4. Get reviewed

Before anything else here, run `bash skills/factory/scripts/gate.sh checks <clone> <branch> <n>` from the factory root and fix what it reports: a commit that touches a check together with other files is refused, and fixing it after the review rewrites the sha the reviewer saw (hello-word #8 and #14 both did).

First run the security scan on what your branch adds, from the factory root: `bash skills/factory/scripts/sast.sh <clone> diff [base]`. It prints `SAST 0` when clean. Fix every `FINDING` test-first before the review, because the gate refuses the branch while one is left, and a fix after the review needs another round. A `nosemgrep` comment or a `.semgrepignore` does not count: the scan ignores both. When a finding is wrong, change the code so it is plainly safe (a constant instead of a variable, a parameterized call), and log the ruling. The scanner is not the review: the reviewer still looks for what no pattern can see, such as who may do what.

Write the review package to a temp file, so the diff never enters your context:

```bash
gh issue view <n> -R <repo> --json title,body --jq '"# " + .title + "\n\n" + .body' > <product>/.factory/out/ticket-<n>.md
git -C <product> log --format='%h %s%n%b' $BASE..HEAD > <product>/.factory/out/review-<n>.txt
git -C <product> diff --stat  $BASE..HEAD >> <product>/.factory/out/review-<n>.txt
git -C <product> diff -U10    $BASE..HEAD >> <product>/.factory/out/review-<n>.txt
```

Start the `reviewer` agent with three paths and nothing else: `.factory/out/ticket-<n>.md`, `.factory/spec.md`, and the review package. Do not tell it what you think of the code, and never tell it what not to flag.

When the review returns:

- **Spec issues, Critical, or Important findings.** Fix each one test-first, commit, then start a fresh `reviewer` scoped to the fix diff and the open findings. It answers addressed or not addressed for each, and flags new breakage in the fix diff only.
- **Minor findings.** Log them as deferred, one row, and move on. To rule that a finding cannot happen, run the case first and cite the output. If you cannot run it, fix it or write the limit beside the documented command.
- **A finding you believe is wrong.** Do not drop it silently. After the round cap, log a ruling saying why the code stands.
- **Cannot verify from the diff.** Check each yourself against the code and say what you found in the log.
- **A finding another ticket owns.** Put it on that ticket, where its builder reads first: `gh issue comment <other#> -R <repo> --body "🤖 codeagent: from the review of #<n>: <the finding>"`. Name it under Carry in your hand-back too.

Keep the review on record. After each round, save the reviewer's final report to `.factory/reviews/issue-<n>.md` (replace the earlier round), and put these two lines at its top:

```
Verdict: APPROVED
Round: <fix rounds so far: 0 when the first review approved>
Reviewed: <the sha the reviewer saw: git rev-parse HEAD at that moment>
```

`Verdict: RULED` when findings stayed open after the last round and you ruled on each. List each as a line `Ruled: <the finding> -> #<issue>`, naming the open issue where it will be fixed (file one if none exists), or `-> carry.<key>` for a fact you hand back under Carry, which the conductor records before it gates. "Harmless" is not a destination: if nothing will fix it, it goes to an issue so the human sees it. The gate reads both lines and refuses when product code changed after the reviewed sha, so a fix made after the last review needs another review round, or it does not land. Commits that touch only the review record, the decision log, or `.factory/evidence/` may follow. `check.sh` is not among them: it decides whether you pass, so it is reviewed too. A finding left open is ruled only with its case run: save the reviewer's reproduction and its output under `.factory/evidence/issue-<n>/` and cite that path in the row and in the review file. A finding you cannot reproduce is logged as `could not reproduce`, with the command you tried. The gate refuses a RULED record that cites no evidence file.

Three fix rounds at most (`max_fix_rounds`): the gate refuses `Round:` above it. If findings are still open after the third, rule on each: fix the load-bearing ones the smallest way, park the rest with a ruling in the decision log.

## 5. A second look for a risky change

Your branch merges on the reviewer's word alone unless the change is risky. Grade it once the review is clean, from the factory root:

```bash
bash skills/factory/scripts/risk.sh <clone> <n> [base] > <clone>/.factory/out/risk-<n>.txt
```

The first line is `RISK low`, `RISK medium` or `RISK high`; the rest are the reasons. The gate grades it again with the same script, so a level you disagree with is not yours to lower. Log a ruling with your reason, and the retro takes it from there.

- **low:** nothing more. Go to 6.
- **medium:** start a second fresh `reviewer` with four paths: the ticket, the spec, the review package, and `.factory/out/risk-<n>.txt`. It reviews the whole diff, looking hardest at the reasons. Treat its findings as in section 4.
- **high:** make a working copy for an adversary, `git -C <product> worktree add /tmp/adversary-<n> HEAD`, and start the `adversary` seat with that path, the ticket as the intent, and `.factory/out/risk-<n>.txt` as its angle of attack: break what made this change risky. Give it, word for word, every test that was refused earlier. Each break it proves is an Important finding. Out of scope, say so in its brief: the walking skeleton's secret scan against a committer who crafts a commit to evade it (it catches accidents, see `slice-tickets`), and anything that needs write access to the repository's own CI. Fix it test-first, get the fix reviewed (section 4), then send the adversary at the new code. Afterwards `git -C <product> worktree remove --force /tmp/adversary-<n>`.

Save the last report to `.factory/reviews/issue-<n>-risk.md`, with these lines at its top:

```
Risk: <the level risk.sh printed>
Verdict: APPROVED
Round: <n>
Reviewed: <the sha it saw>
```

The report names every path `risk.sh` listed, with what was tried against it: the gate refuses one that skips a path. A proof it ran must be replayable after the run: copy each script or input from the adversary's worktree to `.factory/evidence/issue-<n>/` and cite that path. The gate refuses a record that cites `/tmp` or another temp path.

`APPROVED` means the second reviewer approved, or the adversary proved no break. `RULED` means you ruled on each finding left open after three rounds, listed in the file. As in section 4, a code change after that sha needs another look.

When a medium change becomes high after a fix, the gate wants the adversary. Grade again after your last fix.

At the brief's **Low** or **Static** rigor, the adversary gets one pass. Fix what it proves test-first and have the fix reviewed (section 4), but do not send it again: record its report with `Round: 0` or `1`, and list what the fixes changed. The review gets two fix rounds (`low_rigor_fix_rounds`). Change `check.sh` only to add a command; it is not this ticket's to harden.

## 6. Close the ticket

Only after a clean review, or a ruling on every open finding, and the second look when section 5 asks for one:

1. Run `bash .factory/check.sh` one last time. Read the output. It must exit 0.
2. Tick the criteria in the issue body: write the body with each met criterion as `- [x]`, and end any that is not met with `(ruling: <why it stands unmet>)`, then `gh issue edit <n> -R <repo> --body-file <file>`.
3. Log the ticket: commit range, review outcome, evidence path, `#<n>`.
4. Write the pull request description to `.factory/out/pr-body.md` (ignored by git): what changed for the user, how it was proved (the evidence path and the check), the review outcome, and any ruling the human should see. The conductor puts `Closes #<n>` above it.
5. Commit everything on the branch. `git -C <product> status --porcelain` must print nothing.
6. Run the gate yourself: `bash skills/factory/scripts/gate.sh build <clone> <branch> <n> [base]` from the factory root (give the base when it is not `main`). It must print `PASS build` and the risk level. Name a high-risk change in the pull request description, with the reasons and what the adversary tried.

If you cannot finish, leave unmet criteria unticked. Commit work that is green, log exactly what blocks you and what you tried, and add the same as a comment on the issue (`gh issue comment <n> -R <repo> --body-file <file>`). The next attempt continues on this branch and starts from your log.

Sources: superpowers `subagent-driven-development` (fresh context per task, review package as a file, fix loop with a cap, rulings) and `verification-before-completion`; mattpocock `implement-spec` (context pointers, task graph) and `tdd`; pstack `prove-it-works`.
