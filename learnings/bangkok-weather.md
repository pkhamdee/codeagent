# Learnings from bangkok-weather

Runs: 19. Gate failures: 2 (build #10 on unticked criteria, build #23 attempt 1 on CI red). Verify cycles: 2 (NOT VERIFIED, then VERIFIED). Tickets: 10 done (7 sliced, 3 from verify), 0 given up. Checkpoint revisions: 0. Failed promotions: 0.
Scores: brief-fidelity faithful (pass), spec-decides guessed (fail), review-rigor finding-escaped (fail), release-claims unsupported (fail). The guard refused the command that recorded three of them (see proposal 1); they were recorded in `learnings/scores.tsv` after the guard was fixed (#13), against the run's factory commit af17522. No earlier product has scores, so none was below passing before.
Tokens: 2.19M. Time in runs: 6.4 h. Lead time: 17.5 h. Costliest: verify 307k over two cycles, then build #5 196k and build #8 183k. Build used 1.4M, or 64% of all tokens.
Against earlier products (learnings/runs.tsv): this is the first row, so there is nothing to compare yet.

"Row N" is the Nth data row of `.factory/decisions.tsv` in the clone (`/data/factory-work/bangkok-weather`). "Journal" is the conductor's journal, and "observer 1/2" are the observer's report-1.md and report-2.md (both in the session scratchpad). The observer had already found several of these classes, and they are cited, not repeated.

## Earlier fixes
- system-variables Q1 (the guard stops misreading text): **did not hold.** The guard still matches prose inside a command. This is proposal 1.
- system-variables 1 (a refusal stands): held. Refused commands were logged as not run and were not retried (rows 36, 186, 203, 204; the #10 ticks were left for the human, per the journal). It cost something, though. #22's adversary skipped ci.yml mutants because of #5's refusal, which never covered them (journal). The secret scan was banned for the whole product on a refusal whose trigger nobody pinned down (observer 2 #3).
- system-variables 2 (Minor severity): partly held. No verify issue was first raised in a review. The #9 review's Minor 1 (the cap bounds parsed requests, not threads) was still deferred with no run (row 102), and verify 2 proved that a slow-header flood OOM-kills the bare process. The review-rigor scorer graded this finding-escaped.
- system-variables 3 (deploy before verify): held. Verify 1 checked HSTS, egress, the probes and the rate limit on dev (rows 143-145).
- system-variables 5 (documented commands name their tools): held. The #11 reviewers caught umask 077, BuildKit, older Docker and buildx before landing (rows 119-122), and verify found no missing tool. It took 4 review rounds.
- system-variables 4, 6, 7, 8, 9: no chance to show (no counter cleared, the verdict was VERIFIED, no ruling gave less than the idea, the deploy gate passed first time, and no stale PR body was seen).
- myweather 1 (carry): held for runner-to-runner facts (`carry.6-9.fakeupstream`, `carry.*.allowlist` reached their tickets). It failed where the conductor wrote the carry as its own summary. The platform's redirect fact went to the security seat paraphrased (observer 1 #2), and the deploy carry dropped HSTS (observer 2 #1). This is part of proposal 5.
- myweather 2 (DOCKER_HOST): held. #11 built and ran the image (row 110).
- myweather 3 (no kill by name): held, but the rule also fires on prose (proposal 1).
- myweather 4 (no rollback target on a first release): held. The release-claims scorer found that the rollback claim correctly says there is no earlier release.
- myweather 5, 6, 7: no chance to show (there was no secret scan, no index race was seen, and hand-backs were not visible to this run).

## Proposed

### 1. The guard still refuses commands for words in their quoted text, not for what they run (did not hold)
- Evidence:
  - Build #10 failed its gate (journal; ledger `attempts.build:10.failed`). The runner wrote one Bash call that appended decision rows and ticked the issue. One row quoted a reviewer's refused clean-environment command, and the credentials rule matched that quote. The ticket stalled for about 66 minutes until the human ticked the boxes, and the 5 decision rows were never written (journal; observer 2 #4).
  - Verify 2: a seat brief was refused because it named the commands adversaries must not use (row 186).
  - Ship: two commands were refused because their text named a GitHub licenses lookup (rows 203, 204). As a result, RELEASE.md:97 gives an unrun command as a working step. That is why release-claims scored `unsupported`.
  - This retro: a read-only grep of `guard.py` whose pattern held a kill-by-name word was refused. So was a `score.py record` whose evidence text quoted the release note's license command, and three scores could not be recorded.
- Fix: structure, in `.claude/hooks/guard.py`. Match the credentials, kill-by-name and release/settings rules against the words a command executes, not against quoted argument text. In practice: strip single- and double-quoted arguments and heredoc bodies before matching. Keep parsing the argument of `bash -c`, `sh -c` and `eval` as a command. Add cases to `tests/guard_test.py`:
  - allowed: a `log.sh` row and a `score.py` evidence string that quote such commands, and `grep` patterns naming them;
  - refused: the bare commands, the same commands inside `bash -c "..."`, and a heredoc written to a `.sh` file and then run.
- Also a skill edit, `ship-release/SKILL.md`, Attention rules: "Every command in the release note was run in this run with its output in evidence, or is marked `(not run: <why>)`."
- Why this level: a refusal stands under rule 8, so every false match turns into lost work. Prose cannot fix that. Only the matcher can.
- **Question for you:** this changes a safety check. The risk is a command hidden in a quoted argument that some other program executes later (for example `ssh host "..."` or `xargs sh -c`). Should the quoted-text exemption apply only to the factory's own scripts (`log.sh`, `score.py`, `gh ... --body-file`) instead?
- Expect: rows with result `refused` whose command executes nothing forbidden fall to 0, no build gate fails on "unticked criteria (guard refused the tick)", and release-claims passes.

### 2. risk.sh grades the tooling high and the network-facing server medium
- Evidence: every failure found after build traces to tickets graded medium. #21 (/healthz behind the in-flight cap, row 95), #22 (HTTP/0.9 on 3.12), the slow-header OOM (row 192) and the listen-backlog bug CI found (rows 181-182) all trace to #9, the HTTP shell, graded medium. #23 (old observations) traces to #8, graded medium. Meanwhile #5, #6 and #7 were graded high because of `check.sh`, ci.yml and `phone-375.mjs`. They ran 9 adversary passes (550k tokens, 117 minutes), most of it breaking `check.sh` and the phone script (rows 35-38, 51-57, 68-76). #22 was graded high for ci.yml alone (journal). See also observer 2 #5.
- Fix: structure, in `.claude/skills/factory/scripts/risk.sh`:
  - Add a high rule, `LISTENERS`, for added lines that accept connections or parse requests: `BaseHTTPRequestHandler|HTTPServer|socketserver|\.listen\(|createServer\(|ListenAndServe|app\.(get|post|put|delete|use)\(|@app\.route`. Reason: "adds code that accepts network connections or parses requests".
  - Move `JUDGES` from high to medium. `checks_intact` in `gate.sh` already guards an existing check against weakening, and the second reviewer still reads a new check.
  - Fix the awk escape warning at line 56.
  - Add cases to `tests/run.sh`: a diff adding `class H(BaseHTTPRequestHandler)` grades high, and a diff touching only `.factory/check.sh` grades medium.
- Why this level: the grade decides who looks, so only the grade can move the looking.
- Expect: verify-found failures traced to medium or low tickets fall to 0. Build's share of tokens falls below 64%.

### 3. The walking skeleton must build a secret scan the guard will not let it test
- Evidence: row 29 and `carry.all.refused-secret-scan`. The #5 test with sample token strings was refused, and the criterion was ruled unmet. The release note's Attention names it, and the human now has to build it (row 206). The trigger is unproven (observer 2 #3 says guard.py:207 does not match token shapes), but under rule 8 a runner cannot test that. Every product meets this criterion (`slice-tickets/SKILL.md:29`).
- Fix: structure. Make the scan the factory's job, not each product's:
  - Add Semgrep's secrets ruleset to `sast_rules` in `factory.toml` (`p/default p/secrets`; check that `sast.sh` passes several configs). Then `sast.sh diff` in the build gate and `sast.sh all` before release cover secrets.
  - In `slice-tickets/SKILL.md:29`, replace the hook-and-CI recipe with: "The factory's scan (`sast.sh`) covers secrets. The skeleton adds the `.env` / `.env.*` refusal (except `.env.example`) to `.githooks/pre-commit`, tested with file names only, never with token-shaped strings."
- Why this level: a scanner the factory owns is tested once, in the factory's own tests, and no product has to write a fake credential again.
- Expect: no secret-scan criterion is ruled unmet, and no Attention item names an unbuilt secret scan.

### 4. The spec gate passes a cold-reader item the spec declined, and a builder then guesses it
- Evidence: spec-review item 5 (a total deadline including DNS) was declined, though the runner reported "all 34 settled" (row 14; observer 1 #4). #8 ruled DNS outside the deadline (row 82), and the second reviewer reversed it (row 90). Row 95, the in-flight slot covering /healthz, became verify issue #21. The spec-decides scorer graded `guessed`.
- Fix: structure, in `gate.sh spec`. Every numbered item in `spec-review.md` needs a `Resolution:` line that starts `settled (spec.md#<anchor>)` or `declined: <reason>`. The gate fails when an item has neither. `checkpoint.sh` lists the declined items in the checkpoint 2 PR body, so the human sees them.
- Skill edit, `write-spec`: "A cold-reader item about error behavior, timeouts or what a limit covers is never declined. Settle it in the spec."
- Why this level: today the gate accepts any `spec-review.md`, even a 3-byte one (observer 1 #4).
- Expect: spec-decides passes on the next product.

### 5. Security controls drift after the review, and nothing routes the change back
- Evidence:
  - The conductor's carry to deploy said the platform handles I9 and dropped HSTS. It was caught only by the observer and corrected mid-run (observer 2 #1; ledger `carry.deploy.http-redirect`).
  - #21 ruled /healthz out of the 64-request cap, a required control (row 160). security-review.md:55 and :117 still say otherwise at prod (`carry.retro.ship`).
  - The deploy gate checks none of the deploy-stage controls (observer 1 #5).
- Fix:
  - Skill edit, `build-ticket/SKILL.md`, after the rulings rule: "A ruling that changes a required control (`I<n>`) edits that control in `security-review.md` on the same branch, with `Amended by #<n>: <what and why>`, and logs the row as `needs human eyes`."
  - Skill edit, `factory/SKILL.md` §1 step 3: "A carry about a security control quotes the `security-review.md` line with its number, never a summary."
  - Structure (later): `gate.sh deploy` checks the rendered manifests for the controls the security review lists under deploy.
- Why this level: the gate cannot tell that a ruling touched a control. The deploy half can be structure, and the observer has proved that the manifests are already rendered.
- Expect: no stale `security-review.md` line in the next ship's Attention, and no control dropped in a carry.

### 6. Code can land at a sha the gate never saw
- Evidence: two runners went on working after their hand-back, #8 and verify 2 (the verify 2 runner for 19 minutes after PR #28 merged; journal). Nothing ties `land.sh` to the gated sha (observer 2 #6).
- Fix: structure. `gate.sh` writes `gated.<key>=<HEAD sha>` to the ledger on PASS. `land.sh` refuses when the branch head differs, and passes `--match-head-commit <sha>` to the merge. Add a case to `tests/run.sh`.
- Why this level: no prose stops a background process.
- Expect: every landed head equals its `gated.*` sha.

### 7. Cluster steps stall in auto mode with no warning in the conductor's skill
- Evidence: auto mode refused `bootstrap.sh` at deploy, and the line waited for the human's "can you try again" (journal). `onboard` and `promote` are the same kind of step on every product.
- Fix: skill edit, `factory/SKILL.md`, before the first platform script: "bootstrap, onboard and promote change the cluster or the fleet repo. In auto mode, ask the human in one line before the first of them, and run them together after the answer."
- Why this level: the classifier's ruling is outside the factory, so only the conductor's timing can change.
- Expect: no deploy-stage stall on an auto-mode refusal.

### 8. The metrics record is wrong where the retro reads it
- Evidence: build:6 was recorded with `-` tokens and fixed by hand. #10 landed with no second runner, so the record shows only a `fail` row (journal; observer 2 #8).
- Fix: structure, in `metrics.sh end`: refuse `-` tokens unless the outcome is `timeout`. Add an outcome `regate` for a conductor rerun of the gate with no runner, and count it in `summary`.
- Why this level: the retro compares these numbers across products, and nothing else checks them.
- Expect: `unrecorded` stays 0, and `failed` in `learnings/runs.tsv` counts only runs that did not land.

## Rejected
- Verify cycle 2 counted as attempt 2 of 3: you chose a shared counter (system-variables Q4).
- The CI-only red on #23 attempt 1 cost an attempt on an unrelated ticket. Diagnosis found a real backlog bug in #9's code, so CI did its job. Proposal 2 covers the grade.
- #11's 4 review rounds against the 3-round cap (observer 2 #10): the first review plus 3 fix rounds is within the cap.
- The gate trusts any tick, `Verdict: RULED` and the Check-change check on the last commit only (observer 2 #2, #7; observer 1 #1): proven holes, but none cost anything here. Keep them on the observer's list until one does.
- Frame's live request had no saved evidence (observer 1 #7): the spec reran it and saved the fixture (row 11).
- The review-rigor rubric says `factory:verify` issue, but the scorer counted a verify-report note (the OOM flood). A one-line clarification in `scorers/review-rigor.md` would settle it. That is your call, not a class.
- WebKit libraries, Python 3.12 HTTP/0.9, the missing SIGTERM handler: product or machine facts. The SIGTERM handler belongs in a product ticket.

## What worked
- On #23 attempt 2 the diagnose step found a real product bug behind the CI red and fixed the product, not the test (rows 181-182).
- Refusals were logged as not run, every time (rows 36, 186, 203, 204).
- Deploy before verify meant HSTS, egress and the rate limit were checked on the cluster (rows 143-145).
- The #11 review moved Docker portability bugs from verify into build (rows 119-122).
- Carried facts between tickets saved rework: FakeUpstream modes, the page allowlist, and the 3.12 CI job.
