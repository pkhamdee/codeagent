# Learnings from hello-word

**Applied on 2026-12-15:** proposals 1, 2, 4, 5, 6, 7. Changes: 1 keeps `.githooks/` in the gate's and risk.sh's lists, for products that already have a hook; 2 gates the review record only, the risk-graded second look is in the skill; 3 was applied separately, below.
**Applied on 2026-12-15:** proposal 3, the Static level. Changes: the base is files the conductor installs unchanged in the product (`static.sh`) and every gate compares, not a shared image that `onboard.sh` names, so a release still pins and rolls back everything it runs; no script at all at Static; the skipped security stage's approval moves to the spec pull request, which says so; tickets filed by verify do not count against the cap.

Runs: 13 (this retro not counted). Gate failures: 0 recorded as failed runs; 2 build gates were refused once on a mixed check commit and passed after the branch was rewritten in the same run (#8, #14). Verify cycles: 2 (NOT VERIFIED, then VERIFIED). Tickets: 5 done (2 sliced, 1 filed by a builder, 2 from verify), 0 given up. Checkpoint revisions: 0, but no human read a checkpoint: 1 to 4 were merged by `approve.sh` under delegation (ledger `delegated.1`, `.2`, `.3`, `.56`). Failed promotions: 0 (4 Deployments: dev twice, qa, prod).
Scores: brief-fidelity faithful (pass), spec-decides small-gaps (pass), review-rigor unproven-deferral (fail), release-claims unsupported (fail). Below passing on earlier products too: review-rigor (0/2), release-claims (0/2).
Tokens: 1.35M. Time in runs: 1.8 h. Lead time: 3.1 h. Costliest: verify:1 (176k), then build:5 (158k) and deploy (156k). Build used 520k, 38% of all tokens.
Against earlier products (learnings/runs.tsv): per run it is in range (104k tokens a run here, 115k for bangkok-weather). What stands out is the size of the work against the idea: bangkok-weather was a service with an upstream and cost 2.19M; an idea of one HTML file cost 62% of that.

"Row N" is the Nth data row of `.factory/decisions.tsv` in the clone (`/data/factory-work/hello-word`). The scorer seats counted file lines, so a row they cite in `learnings/scores.tsv` is one higher than the same row here. "Ledger" is `.factory/ledger` in the clone.

Not run in this retro, refused: a probe script that fed sample commands to `guard.py` to pin the triggers of rows 110 and 114. Refusal: `factory guard: promote.sh belongs to the conductor ... [matched: 'bash skills/platform/scripts/promote.sh']` (the text sat in a heredoc written to a `.py` file, which the guard reads by design). Not retried. So the triggers of rows 110 and 114 are read from `guard.py`, not proven; proposal 5 says where.

## Earlier fixes

`learnings/bangkok-weather.md` has no "Applied on" note. What was applied is read from the factory's code at b206a95.

- bangkok-weather 3 (the factory owns the secret scan): not applied. `factory.toml:59` is still `sast_rules = "p/default"`, and `slice-tickets/SKILL.md:29` got prose instead ("a net for accidental commits ... keep it to these patterns"). **The prose did not hold.** The second look of #5 broke the scan under odd git settings, the builder filed #8 for it (row 41), and #8 cost 102k tokens. This is proposal 1.
- bangkok-weather 1 (the guard reads command words, not quoted text; applied as `unquoted()` at `guard.py:204`): **partly held.** No build gate failed on a refused tick, and decision rows that quote commands were written. Its Expect also said release-claims would pass: it did not (unsupported again, for another cause, proposal 4). Two refusals of harmless commands remain (rows 110, 114): proposal 5.
- bangkok-weather 2 (risk.sh): half applied. `JUDGES` is medium (`risk.sh:49`); the `LISTENERS` high rule is absent. Build's share of tokens fell from 64% to 38%, as expected. "Verify failures traced to medium or low tickets fall to 0" did not show: #13 traces to #5 (medium), and #14 to the deploy stage, which has no grade at all (proposal 2).
- bangkok-weather 4 (the spec gate wants a Resolution for every cold-reader item; `gate.sh:186-193`): held. 33 items, 27 changed, 6 declined with reasons (row 12), and spec-decides passed (small-gaps), up from guessed.
- bangkok-weather 5 (a ruling that changes a control amends `security-review.md`): not applied (`build-ticket/SKILL.md` has no "Amended by"). No control was ruled away here; see Rejected for the spec lines that went stale.
- bangkok-weather 6 (land only the gated sha; `gate.sh:401`): held as far as the record shows. Both rewritten branches were gated again before landing (rows 56, 102), and no runner worked after its hand-back.
- bangkok-weather 7 (cluster steps in auto mode; `factory/SKILL.md:145`): no chance to show. Approval was delegated.
- bangkok-weather 8 (metrics): held. `unrecorded` and `failed` are 0 in `learnings/runs.tsv`, and every row of `metrics.tsv` has tokens.
- system-variables 1 (a refusal stands): held. Rows 29, 30, 58, 81, 85, 110, 114 are each logged as not run with the exact refusal, and none was retried. Row 39 found an honest proof of the same property with no hook skipped.
- system-variables 2 (never Minor when a documented command fails): no chance to show. Neither verify failure was raised in a review.
- system-variables 3 (deploy before verify): held. Both verify failures were found on the running image and dev (rows 74, 75).
- system-variables 5 (documented commands name their tools; umask 077 and `DOCKER_BUILDKIT=0` builds): held (row 69). It did not cover a Windows checkout (#13), which is Rejected below.
- myweather 1 (carry): held. 29 carried facts reached their stage or ticket (ledger `carry.*`); #6 and #8 used theirs (rows 44 to 51).
- myweather 4 (no rollback target on a first release): held (row 117).
- The rest: no chance to show.

## Proposed

### 1. Every product pays to build, harden and argue about the same secret scan (did not hold)
- Evidence:
  - Third product in a row. bangkok-weather ruled its scan unmet (its row 29); bangkok-weather-lite's adversaries broke it three tickets running (`slice-tickets/SKILL.md:29` says so); here the second look of #5 found three Important breaks (row 38), then a fourth, which became ticket #8 (row 41; `.factory/reviews/issue-5-risk.md:59-68`). #8 cost 102k tokens and 11 minutes, about as much as the security review and the brief together, on a product whose repo can hold no secret.
  - The scan drew 4 of this run's 7 refusals: rows 30, 81 and 85 (hook-skipping), and the `carry.verify.scan` item nobody could run. That item is in the release note's Attention.
  - The scope line that says "not a control against a crafted commit" is given to the adversary seat only (`build-ticket/SKILL.md` section 5, **high**). The medium path, a second reviewer, gets no such line, and `.githooks/` is itself what grades the ticket medium (`risk.sh:23,49`). So the scan's own file summons the reviewer who then attacks it.
  - The hook is also a check (`gate.sh:48`), so every commit of #8 needed a `Check-change:` line, and the branch was rewritten after review (row 56).
- Fix: structure, as bangkok-weather 3 proposed, now with the cost known.
  - `factory.toml`: `sast_rules = "p/default p/secrets"` (check that `sast.sh` passes several configs; add a case to `tests/run.sh` with a file holding a token-shaped string joined from two halves). `sast.sh diff` in the build gate and `sast.sh all` before release then refuse a committed secret.
  - `slice-tickets/SKILL.md:29`: replace the bullet with "No secret scan to build: the factory's own scan (`sast.sh`) covers secrets on every branch. The skeleton adds `.env` and `.env.*` (except `.env.example`) to `.gitignore`."
  - `risk.sh:23`: drop `|^\.githooks/` from `JUDGES`, and `gate.sh:48` the same from `CHECKS`, once no product writes a hook.
- Why this level: the prose fix was tried and a second reviewer never saw it. A scanner the factory owns is tested once.
- **Question for you:** a product then has no local pre-commit net; a secret is caught at the build gate, after it is in a local commit but before any push. Is that enough?
- Expect: no ticket whose title names the secret scan; no decision row with result `not run` that names the hook; at Low rigor the walking skeleton costs under 120k tokens (158k here).

### 2. The deploy stage writes the server with no reviewer and no risk grade, and verify pays for it
- Evidence:
  - The tickets stage gave the server, image, manifests and smoke test to the deploy stage, with every required control but the CI workflow one (row 27; ledger `carry.deploy.controls`). `deploy-pipeline/SKILL.md` and `stages/deploy.md` name no reviewer and never run `risk.sh`. The release note says so itself (`RELEASE.md:46`).
  - Verify failure #14 (the Content-Security-Policy header sent twice on a 416, against a required control) is in `deploy/nginx.conf`, written in that stage (row 60). It cost one whole extra cycle: build:14 116k, verify:2 140k, plus a second dev promotion.
  - The same file, changed by ticket #14, was graded medium and got a second reviewer who tried 16 Range forms (row 98). The first writing of it got nobody.
  - Deploy was also the third costliest run (156k), so the stage is not small.
- Fix: structure plus a skill edit.
  - `deploy-pipeline/SKILL.md`, before the gate: "Run `risk.sh` on your branch and have the diff reviewed as `build-ticket` sections 4 and 5 do: a fresh `reviewer` with the spec, the security review and the diff; at medium a second reviewer; at high an adversary on a working copy. Save `.factory/reviews/deploy.md` and `deploy-risk.md` with the same four header lines."
  - `gate.sh deploy`: require `.factory/reviews/deploy.md` with `Verdict: APPROVED` or `RULED` and `Reviewed: <sha>` an ancestor of HEAD, as the build gate does for a ticket. Add both cases to `tests/run.sh`; update `stages/deploy.md` and `factory.yaml` together (`tests/contract_test.py`).
- Why this level: the build gate already proves that only a required record gets a review done. A carry asking the runner to "be careful with controls" is what this run had.
- Expect: no `factory:verify` issue whose fault is in a file first written by the deploy stage; verify cycles fall to 1 on a product whose tickets pass review.

### 3. Nothing sizes the line to the idea: Low rigor caps tickets and rounds, but not the spec, the controls, or the server
- Evidence:
  - Idea: "create 1 html file show hello word" (`.factory/idea.md`). Result: a 238-line spec, a 110-line security review with 20 required controls, 5 tickets, 2 verify cycles, 173 tracked files, about 1,500 lines of tests and proof scripts around a 15-line page.
  - The stages before any code cost 247k tokens (frame 45k, spec 75k, security 52k, tickets 75k). Low rigor changed none of them: `frame-idea/SKILL.md:94` sizes only tickets, fix rounds, adversary passes and attempts.
  - Row 5 is where it was decided: "the factory carries every product to production", marked open for the human. Nobody read it, because the checkpoints were delegated. Everything after row 13 (the nginx server, its 20 controls, the NetworkPolicy probe, #14, cycle 2) follows from that one ruling.
  - Both verify failures were in what the factory added, not in what the idea asked for: #13 in the check scripts' line endings, #14 in a security header on the server. All 10 done predicates held in cycle 1 (row 71).
  - The ticket cap did not bind: 2 were sliced, then a builder filed a third (row 41) and verify two more.
- Fix: structure, with a question first.
  - `frame-idea/SKILL.md`, Rigor: add a level below Low, **Static**, for a product with no server-side code, no input, no data and no network call of its own. The brief then says "Served by the platform's static server" under Release target.
  - `skills/platform/`: one shared static-file image and manifest base (nginx, the hardening and headers this run's 20 controls describe, the NetworkPolicy), tested once in `tests/run.sh`. `onboard.sh` uses it for a Static product, so the product repo holds only its files, `check.sh` and a 3-line `deploy/` that names the base.
  - `gate.sh`: at Static, the security stage is skipped (the base carries the reviewed controls; `factory.yaml` routes spec to tickets), the deploy gate accepts the shared base, and `gate.sh tickets` refuses more than 2 tickets. A ticket filed mid-build or by verify counts against `low_rigor_max_tickets` unless it breaks a done predicate or a required control.
  - Smaller, if you do not want a new level: `checkpoint.sh` prints in every checkpoint body the counts so far (spec lines, required controls, tickets, tokens spent) beside the idea's own words, so the size is visible before the merge; and `approve.sh` copies each `needs human eyes` row into the delegation record.
- Why this level: a skill line telling the spec or the security seat to "be brief at Low" fights each seat's own job. The controls were individually right for an nginx server on a public cluster; the waste is that every static product would write and re-prove them.
- **Question for you:** is a shared static base worth owning in the platform, or is a one-file idea simply not what the factory is for? If the second, a line in `frame-idea` that stops with "this idea needs no factory: here is the file" is the cheaper fix.
- Expect: the next product with no server-side code finishes in under 8 runs and under 600k tokens, with 1 verify cycle.

### 4. The release note states facts the ship stage cannot see (release-claims fails on both scored products)
- Evidence:
  - `score.py trend`: "Release note claims are proven" 0/2 (bangkok-weather unsupported, hello-word unsupported).
  - Here: `RELEASE.md:41,123-124` say QA and prod were "Never deployed", inferred from a TLS certificate mismatch (`.factory/evidence/ship/environments.txt:6,14`). `RELEASE.md:128` describes rollback from v0.1.1 on from the runbook alone. Row 110: the tag listing was refused, so "first release" was taken from the record too.
  - The fact was one allowed command away: `gh api repos/<repo>/deployments` lists what each environment has run (this retro ran it: dev twice, then qa and prod after ship).
- Fix: skill edit, `ship-release/SKILL.md`.
  - Version step (line 37): "Read what has been released and deployed from GitHub, and save both outputs under `.factory/evidence/ship/`: `gh release list -R <repo>` and `gh api repos/<repo>/deployments --jq '.[] | \"\\(.environment) \\(.ref) \\(.created_at)\"'`. An environment with no Deployment has never run the product. Do not infer that from a URL."
  - Attention rules (line 90), add: "Every command or mechanism the note describes was run in this run with its output in evidence, or is written as `(not run: <why>; described from <file>)`."
- Why this level: only judgment can tell a proven claim from an inferred one, which is why a scorer measures it; the edit gives the runner the command it lacked. bangkok-weather 1 proposed the second line and it was not applied.
- Expect: release-claims passes on the next product.

### 5. The guard still refuses two harmless things a stage skill asks for
- Evidence:
  - Row 110: the listing of release tags, which `ship-release/SKILL.md:37` prescribes, was refused as "creating or moving a tag". `guard.py:307` allows `git tag` only when `-l`, `--list`, `--points-at` or `--contains` comes first, so a bare `git tag` (which only lists) or `git tag --sort=... -l` is refused. Which form the runner typed is not recorded.
  - Row 114: the first writing of `RELEASE.md` was refused because its text quoted the runbook's rollback command. `statements()` exempts a heredoc only in the exact form `cat > x.md <<'WORD'` at the end of its line (`guard.py:186`); any other way of writing a document in Bash is read as commands. The note then lost the exact command the ship skill asks "Left for you" to give.
  - `ship-release/SKILL.md:27` gives `gh repo view <repo>`, which the guard accepts, but the runner contract says "pass `-R` to every gh command", and `gh repo view -R` and `gh api -R` are not gh syntax (ship hand-back; this retro hit the second).
- Fix:
  - Structure, `guard.py:307`: allow the listing forms, `\bgit\s+tag\b(?!\s*($|[;&|])|\s+(-\S+\s+)*(-l|--list|--points-at|--contains|--sort\S*|-n\d*)\b)` is the idea; write it with cases in `tests/guard_test.py` (allowed: bare `git tag`, `git tag | head`, `git tag --sort=-v:refname -l 'v*'`; refused: `git tag v1`, `git tag -a`, `git tag -d`, `git tag -f`).
  - Skill edit, `workers/stage-runner/worker.md` (then `bin/sync-agents`): "Write a document (`.md`, a release note, a report) with the Write tool, never with a shell heredoc: the guard reads heredoc text as commands." And in point 4: "`gh repo view <owner/repo>` and `gh api repos/<owner/repo>/...` name the repository in their own argument and take no `-R`."
- Why this level: the tag rule is a matcher and only the matcher can change. For documents the guard's caution is right (a heredoc can write a script), so the fix is to stop sending prose through Bash.
- **Question for you:** the Write tool is not checked for command text today (system-variables, Question 1 table). This proposal leans on that. If you would rather the guard read Write too, the exemption has to key on the file's extension instead.
- Expect: no ship row with result `not run` for a tag listing or for writing its own release note.

### 6. A mixed check commit is found by the gate after the review, so the reviewed sha is rewritten
- Evidence: #8 (row 56) and #14 (row 102). Each branch passed two reviews, then the gate refused a commit that touched a check together with another file, and the runner rewrote history. The review records were edited to name a sha the reviewers never saw ("the tree is equal" is the runner's word). `build-ticket/SKILL.md:46` was extended mid-run to list what counts as a check (factory PR #27, 09:20Z), and #14, built at 11:00Z, still hit it: its commit touched `deploy/smoke.sh` and `.factory/verify/served-copy.sh`, and the allowed companions are checks, tests, reviews, evidence and the decision log (`gate.sh:74`), not the verify harness.
- Fix: structure.
  - `gate.sh`: add a stage word `checks` that runs only `checks_intact` on the branch and prints PASS or the same failure (`gate.sh checks <clone> <branch>`); it is read-only, so the guard's allow-list for `gate` covers it.
  - `build-ticket/SKILL.md`, section 4, first line: "Before you start the reviewer, run `bash skills/factory/scripts/gate.sh checks <clone> <branch>` and fix what it reports, so the sha the reviewer sees is the sha that lands." Same line in `deploy-pipeline`.
  - `gate.sh:74`: add `^\.factory/verify/` and `^\.factory/VERIFY\.md$` to the companions a check commit may touch: the harness is proof scripts, and a new smoke check and its breaking-edit proof belong in one commit.
  - `tests/run.sh`: a commit touching `deploy/smoke.sh` and `.factory/verify/x.sh` with a Check-change line passes; with `src/app.js` it fails.
- Why this level: the rule was already in prose, twice, and the second time was after the prose was sharpened.
- Expect: no decision row that says a branch was rewritten after the gate refused it; every `Reviewed:` sha is an ancestor of the landed head.

### 7. At the round cap an Important finding is deferred on the reviewer's word (review-rigor fails on both scored products)
- Evidence: `score.py trend`: "Reviews catch what verification would" 0/2. Here: unproven-deferral, row 41. The second look's fourth Important finding was ruled into #8 because Low rigor caps fix rounds at two, and the row cites the review file, not a run. Rows 37 and 40 defer Minor findings the same way. (On bangkok-weather the label was finding-escaped, a deferred Minor that verify then proved.)
- Fix: skill edit plus one gate line.
  - `build-ticket/SKILL.md`, where `RULED` is defined: "A finding left open is ruled only with its case run: save the reviewer's reproduction and its output under `.factory/evidence/issue-<n>/` and cite that path in the row and in the review file. A finding you cannot reproduce is logged as `could not reproduce`, with the command you tried."
  - `gate.sh build`: when a review record says `Verdict: RULED`, it must cite at least one path under `.factory/evidence/issue-<n>/` that exists.
- Why this level: the rubric's judgment (was the deferral right) stays with the scorer; the gate can only check that a run stands behind it. If proposal 1 is applied, the finding that caused this one disappears, but the class is two products old.
- Expect: review-rigor at or above passing on the next product.

## Rejected
- Fixed during the run, nothing left to propose: a GitHub 502 failed #5's first land (land retries a 5xx, factory PR #27); #6 and #8 built side by side conflicted on `.factory/decisions.tsv` (rows merge on sync, PR #27); the guard read a relative `--body-file` from the factory root (PR #27); `land.sh` read the pull request number and checks from stderr (PRs #28, #29); the NetworkPolicy proof needed a pod no runner may create (row 76; `netprobe.sh`, PR #30, used in cycle 2, row 107). These fixes are why build:8 shows 11 run minutes inside 79 minutes of wall time (`metrics.tsv`).
- Row 58, the server-side dry run refused as a cluster change: it does talk to the API server, the guard is right, and the dev promotion proved the manifests 80 seconds later.
- Row 29, the lookup of another repository's newest release refused: the repository limit is the point. The pin matched the factory's own CI.
- #13, a Windows `core.autocrlf` clone: a true failure of predicate 9, but one product and one setting. If it recurs, add `* text=auto eol=lf` to the skeleton's files in `slice-tickets`.
- Spec lines left stale by tickets (`spec.md:101` on `.gitattributes`, the Module 3 table without Range; rows 91, 99): named in the release note for the human. bangkok-weather 5 covers controls; a spec line that a verify ticket overrode has cost nothing yet.
- WebKit cannot start on this machine (row 78): a machine fact, third product running, and the ruling was sound for a page with nothing to focus.
- 13 of 17 adversary findings in cycle 1 dropped (row 82): the drop rule worked; the cost is inside verify:1's 176k and belongs to proposal 3.
- The retro skill's own `gh api repos/<repo>/deployments` has no `-R` while the contract says every gh command takes one: covered by proposal 5's worker line.
- bangkok-weather.md has no "Applied on" note, so this retro had to read the code to learn what was applied. Not a run lesson; a note from you when you apply this file would save the next retro the same reading.

## What worked
- A refusal stood every time, and once led to a better proof instead of a gap: row 39 exercised the scan's range mode with no commit and no skipped hook.
- The carry held 29 facts (ledger `carry.*`), including the security seat's `merge_slashes` fact to deploy (row 60) and #5's "never negate a pipeline ending in `grep -q`" to #6.
- Deploy read its own rendered manifests and caught a kustomize label transformer rewriting the NetworkPolicy's Traefik selector, which would have shut the ingress out, then made it a test (row 66).
- Deploy before verify found both real failures on the running image (rows 74, 75), and cycle 2 was scoped to the diff (row 103): 140k against cycle 1's 176k.
- The spec gate's Resolution rule moved spec-decides from guessed to small-gaps in one product.
- Unblocked tickets built side by side (#6 with #8, #13 with #14; `metrics.tsv` start times), which is most of why lead time was 3.1 h against bangkok-weather's 17.5 h.
- The brief kept "Hello Word" as written and said so (row 2), instead of correcting the human.
