# Learnings from popzite

## Update after v0.1.1 (second retro, 2026-11-30)

Runs: 78 recorded in `state.json` history, plus this retro. Gate failures: 26 (no new ones since v0.1.0). Verify passes in history: 9, all NOT VERIFIED, plus two verify runs that left commits and logs but no history line (see 10). Tickets: 42 filed, 39 done, 3 deferred by the human (40, 41, 42). v0.1.1 shipped on a NOT VERIFIED verdict by the human's release decision in `idea.md`.

The v0.1.1 cycle (tickets 31 to 42) adds evidence to proposals 1, 2, and 5 below and raises four new ones (9 to 12). Proposal 3 (429s) did not recur in this cycle. That says nothing about the fix, which is still needed.

### New evidence for earlier proposals
- **1 (the same story fails again).** It held through the whole v0.1.1 cycle. Keys: 18, 20, 29, 31, then 35. Layout on short or narrow windows: 33, 34, 39, then 42. The README's Redis safety: 36, 37, then 40. Docs that turned false after a later commit: 36, 38, then 41. Row 399 shows a verify run reaching the class fix by itself ("allow list ... because two verify rounds in a row found keys a deny list missed"), two cycles late.
- **2 (deny list over an open set).** Ticket 31 widened the deny list once more (row 380). The next verify still found keys (row 399), and ticket 35 replaced it with an allow list (row 408). After that, verify found no more key failures. This confirms the fix.
- **5 (`check.sh` skips the store contract quietly).** Tickets 34, 35, 37, 38, and 39 all closed with "store contract skipped: docker not available" (rows 407, 412, 435, 440, 447). Tickets 31, 32, 33, and 36 found `DOCKER_CONTEXT=rancher-desktop` again by hand (rows 384, 389, 394, 418). So 5 of 9 tickets in the cycle closed with the Lua Cap script untested.

### 9. Run logs get overwritten after an unblock, so the retro loses its evidence
- Evidence: `run_claude` writes `.factory/logs/{runs:03d}-{stage}.json` (`bin/factory:385`), and `unblock` resets `runs` to 0 (`bin/factory:572`). The product had four unblocks, so `logs/` holds 39 files for 78 runs. `012-verify.json` is from 2026-11-30 and `012-build.json` from 2026-11-29. The quota-failure logs of the first cycle are gone. This retro could not read the log of any run before the last unblock.
- Fix: structure. In `run_claude`, name the log by the history length or by a timestamp, never by `runs`. For example `f"{len(st['history']) + 1:03d}-{label}.json"`, or `f"{time.strftime('%Y%m%dT%H%M%S')}-{stage}.json"`. Keep `runs` only for the budget.
- Why this level: a one-line code change, and no agent can work around a missing log.

### 10. A verify run left no history line, and the orchestrator then ran verify again on unchanged code
- Evidence: verify commit `0e5a777` (2026-11-30 07:05Z, rows 419 to 427) filed tickets 37 to 39, and `state.json` has no history line for it. The next run was verify again, not build 37. `008-verify.json` says "No build ran in between: the orchestrator started verify again instead of build 37" (rows 428 to 431). One whole verify run spent on byte-identical code. The verify pass that filed 40 to 42 (commit `0d489b2`, `012-verify.json`) also has no history line.
- Fix: structure, in `_advance`. Before it starts a verify run, check whether `verify-report.md` was committed after the last commit of the last passed build and whether any ticket is `ready`. If both hold, run the verify gate on the existing report first (a resume, not a new run). If it passes, apply the usual `rebuild` path and go to build. Also save `state.json` (or write a `run started` history line) before `run_claude`, so a killed orchestrator leaves a trace.
- Why this level: the agent did the right thing by reporting it (row 428). Only the orchestrator can avoid starting the run.

### 11. Decision rows with invented timestamps
- Evidence: builds 37 to 39 ran between 07:18Z and 07:47Z (history runs 9 to 11). Their rows 436 to 447 are stamped `08:00:00Z` and `09:00:00Z`, which is in the future of the runs that wrote them. Rows 448 to 454 then go back to `08:00:00Z`. The log is append-only and timestamped so a human can line it up with commits and history. These rows cannot be lined up. `decision-log` already ships `scripts/log.sh`, which stamps the time, and these runs skipped it.
- Fix: structure. In every gate, after the stage-specific check, read the rows added to `decisions.tsv` since `head_before`. Fail with "decision row N has timestamp T outside this run (S to E). Log with .claude/skills/decision-log/scripts/log.sh" when a timestamp falls outside `[ctx['started'] - 60, now + 60]`.
- Why this level: the script already exists, and prose says to use it. Only a gate makes skipping it fail.

### 12. A reviewer Minor deferred by the build broke a brief anti-goal and came back as a verify ticket
- Evidence: row 393. Ticket 33's reviewer flagged that the Picture moves at high counts with a wide font, and the build deferred it as a Minor. The next verify filed ticket 34 for it (row 398: "the brief's no-layout-shift goal and anti-goal outrank ticket 33's accepted-Minor ruling"). This cost a build and part of a verify cycle.
- Fix: skill edit to `review-change`, in the severity rules: "A finding that would break a brief goal or anti-goal is Important at least, however rare the input. Name the goal in the finding." Add to `build-ticket`, where it handles review findings: "Before you defer a Minor, check it against the brief's goals and anti-goals. If it touches one, fix it."
- Why this level: no gate can tell which finding touches which goal. The reviewer already has the brief and is the cheapest place to catch it.

### Rejected in the v0.1.1 cycle
- The `node_modules` symlink into a worktree that `npm ci` emptied (row 445): it happened once, cost nothing tracked, and the run wrote the lesson down itself.
- A verify run that reused last round's adversary findings and did not start new ones (row 429): the right call on unchanged code. Proposal 10 removes the run itself.
- Docs checks that pin exact phrasings (rows 434, 439): a tradeoff each ticket ruled on, not a mistake.
- Fixed e2e ports 8090 and 8091 (row 449): a product detail. Proposal 4 already says to listen on port 0.

### What worked in the v0.1.1 cycle
- The verify run ruled an allow list on its own (row 399), and it closed the keys family for good. The ruling format "If wrong: ..." made the cost easy to judge.
- Reviewers caught real Importants: a copied image reference that would break on the first pin (row 418), and a doc line that contradicted another (row 438).
- One build run corrected its own false evidence claim in a later row (row 386) and did not edit the earlier row. That is what the append-only rule is for.

---

## First retro (after v0.1.0)

Runs: 65 recorded in `state.json` history, plus this retro. Gate failures: 26. 18 of those were usage-limit 429s, 4 were other `claude` exits (2 API timeouts in spec, 1 laptop sleep, 1 unknown), 3 were `check.sh` or a missing artifact, and 1 was a verify run that ended early. Verify passes: 6 that wrote a report, all NOT VERIFIED. Two of them hit `max_verify_cycles`. Tickets: 32 filed, 30 done, 2 deferred by the human (31, 32). The tickets given up during the run (11, 12, 17, 18) were all given up because of the quota, and all were built after an unblock. The product shipped as v0.1.0 on a NOT VERIFIED verdict, by the human's release decision in `idea.md`.

The pattern behind the big numbers: 14 of the 18 tickets verify filed (15 to 32) belong to four families, and each family came back verify after verify. Each round fixed the instance an adversary found, and the next round's adversary found the next instance.

## Proposed

### 1. Verify fixes the instance, and the same story fails again next cycle
- Evidence: story 33 (a bad setting or a refusing Redis fails loudly) got tickets 17, 19, 23, 27, 30, and 32. Story 35 (clean SIGTERM exit) got 16, 21, 25, and 28. The key rules got 18 and 20 (stories 2, 8), then 29 and 31 (story 4). Decision rows 221, 265, 293, 334, 355, 368. Two verify blocks (`BLOCKED-1795994849`, `BLOCKED-1796014278`) both say "sent the product back to build 3 times".
- Fix: structure, plus a skill edit that the structure enforces.
  - `bin/factory`, verify gate: for each ticket the run filed, read its `**Stories:**` line. If any story on it was already on a ticket an earlier verify cycle filed, the new ticket must have a `## Class` section. The section names the family, lists the whole input space (every Redis error reply family, every UI Events key table, every shutdown timing window), and says how the fix covers all of it. Fail the gate if the section is missing: "ticket NN repeats story S from ticket MM and has no ## Class section".
  - `verify-product` skill, after the step that files tickets, add: "Before you file a ticket, look up its stories in the earlier tickets. If an earlier verify ticket already covered a story, this finding is a class, not a bug. Write a `## Class` section that lists the whole input space the rule covers, and make the done criteria test all of it (a table-driven test over the full list), not only the case the adversary found."
  - `build-ticket` skill: "A ticket with a `## Class` section is done only when a test drives every member of the listed space. Fixing only the reproduced case does not tick it."
- Why this level: prose alone already existed in spirit (`principles`), and four families still recurred. The `**Stories:**` line is already on every ticket, so the gate can check it with no new format.

### 2. A spec rule over an open-ended input set used a deny list
- Evidence: row 23, "every key pops except a fixed excluded set". Rows 355/359 and 368: two verify cycles each found more keys the list missed (FnLock/Hyper/Super/Symbol, then F13 to F24, Browser*, media keys). Redis refusals went the same way (rows 265, 365, ticket 32): each round matched one more error reply.
- Fix: skill edit to `write-spec`, in the section on rules and rulings: "When a rule splits an open-ended set (keys, error replies, signals, header values, locales), name the source that lists the whole set (for keys, the UI Events `key` tables) and rule which side unlisted and future members fall on. Prefer an allow list for 'what triggers an action' and a class match (all `ERR`/`WRONGPASS`/`NOAUTH` replies, all non-printable keys) for 'what counts as failure'. A hand-picked deny list needs a ruling that says why, and what it costs if a member is missing." Add to the `cold-reader` spec-check brief in the same skill: "For every list in the spec, check that it matches the brief's wording in full (the brief said 'F-keys and browser shortcuts'; the spec stopped at F12)."
- Why this level: this is a design judgment made in one spec run. No gate can tell a good partition from a bad one, but the cold reader already reads the spec against the brief, so it is the cheapest place to catch it.

### 3. Usage-limit 429s burn attempts, give up on tickets, and block the product
- Evidence: 18 of 26 gate failures. Each burst used all 3 attempts in under 10 seconds: frame runs 1 to 3, build 11 and 12 (runs 14 to 19, then `BLOCKED-1795924860` with both tickets given up), verify runs 5 to 7, build 17 and 18 (runs 4 to 9, `BLOCKED-1795959471`). Each one needed a human unblock, and that unblock also reset `verify_cycles` and `runs`.
- Fix: structure, in `run_claude` in `bin/factory`. Parse the JSON in `r.stdout`. If `api_error_status == 429` or `api_error == "usage_limit_reached"`, return a separate result (for example `("quota", reset_text)`) that `_advance` handles without counting an attempt, giving up on a ticket, or adding a feedback line. Then either sleep until the reset time in `result` ("resets 4pm (Asia/Bangkok)") or a fixed back-off from `factory.toml` (`quota_wait_min`), or block with "usage limit reached, resets at ...". Do the same for a run with `num_turns == 1` and `is_error` true. That is never the agent's fault.
- Why this level: no agent can act on this. Only the orchestrator sees it.

### 4. A new or touched test is not proven stable before commit, and flakes fail later gates
- Evidence: build 18 failed its gate because the Picture box was read during its bounce (`feedback["build:18"]`). Ticket 24 was filed for it: 38 of 150 runs failed at `--repeat-each=10` (row 310). Build 28 failed its gate on `EADDRINUSE` from a test port. Ticket 26 was filed for a fake-Redis flake (about 3 runs in 20, row 323). Ticket 22 was "npm test passes on a fresh clone". The e2e keys race from ticket 29 failed 1 of 6 runs in verify and failed again in ship (row 375). Row 148 already said it: "A flaky test in the check costs every later ticket a retry".
- Fix: skill edit to `tdd-loop`, in its rules for tests: "Before you commit a test, run that test file under load until it is stable: `--repeat-each=20 --workers=<cores>` for Playwright, a loop of 20 for `node --test`. Record the count in the decision log. Never pick a port yourself. Listen on port 0 and read back the port you got. Never assert on layout during an animation. Wait for the animation to finish. Await every listener install before you send the event." Add to `review-change`, under standards: "A new test with no repeat-run evidence in the decision log is an Important finding."
- Why this level: a structure version (the build gate reruns the spec files changed in the diff with `--repeat-each`) is better but runner-specific. Propose it as a follow-up: the walking-skeleton ticket in `slice-tickets` could ship `check.sh --stress <files>`, which the build gate calls on the test files changed in `head_before..HEAD`.

### 5. `check.sh` quietly skipped the Redis contract on this machine, and tickets closed on it
- Evidence: plain `docker` uses the `rd-ssh` context, which does not answer. Only `DOCKER_CONTEXT=rancher-desktop` works (rows 57, 186, 199, 261). `check.sh` skips the store contract when `docker info` fails, so the gate passed tickets 15, 16, 25, 26, and 29 with the Lua Cap script untested (rows 232, 247, and RELEASE.md Proof). Every run spent turns finding the context again.
- Fix: structure, two parts.
  - `factory.toml` gets an `[env]` table that `bin/factory` adds to the `env` of every run and of the gate's `check.sh` call, for example `DOCKER_CONTEXT = "rancher-desktop"`. Machine facts then live in one place, not in each product's VERIFY.md.
  - `verify-harness` / `slice-tickets` skill (walking skeleton): "When `check.sh` skips a tier because a tool is missing, it prints one line that starts with `check: SKIPPED`." The build gate in `bin/factory` greps the check output for that prefix and appends the skipped tiers to the run's history line, so the skip shows in `state.json` and the release note without anyone having to remember it.
- Why this level: a skip that is legitimate in CI (no Redis there) cannot be made a failure, but it can be made visible. The context is a machine fact, so it belongs in config, not in skills.

### 6. A headless run ended its turn while a background adversary was still running
- Evidence: row 309, run 10 of the verify cycle: `stop_reason end_turn`, result text "One adversary is still running.", gate reason "verify-report.md was not written by this run". It cost one whole verify run.
- Fix: skill edit to `interrogate`, step 2 (where it starts three `adversary` agents): "This may be a headless run. It exits the moment you end your turn, and nothing wakes it. Start the adversaries with `run_in_background: false`, or wait for every one of them to report before you end a turn. Never end a turn to wait for a notification." Add the same line to rule 7 in the factory section of `CLAUDE.md`, since `build-ticket` (reviewer) and `write-spec` (cold reader) start subagents too.
- Why this level: the gate already catches the result. Only the agent can prevent it. One line costs nothing.

### 7. One response that tries to emit a whole large artifact hits the 600 s API timeout
- Evidence: spec runs 2 to 4 all failed. Row 14: 32,826 output tokens billed and no file on disk. Row 16: attempt 2 planned to write in sections and still sent one oversized request. `BLOCKED-1795875445`. The product was blocked a whole cycle. `spec.md` ended at 51 KB and `VERIFY.md` at 67 KB.
- Fix: skill edit to `write-spec` (and the same sentence in `verify-harness`, whose VERIFY.md got just as large): "Write a large document in pieces. Create the file with its headings, then add one section per Edit call, each under about 4 KB, and commit after each artifact. Never write more than about 4 KB in one tool call." Optionally, `bin/factory` could pass `API_TIMEOUT_MS` from `factory.toml`, but a bigger timeout only hides the cause.
- Why this level: only the agent controls how much it writes per call.

### 8. The laptop slept during runs
- Evidence: row 80, build 03 attempt 1 exited 143 after macOS slept at 1% battery. Row 217: a verify run threw out page-test results because sleeps of up to 17 minutes fell inside them.
- Fix: structure. On darwin, `bin/factory run` starts its child runs under `caffeinate -i -s` (or the orchestrator holds one `caffeinate -w <pid>` for its whole life). It also prints a warning when on battery (`pmset -g batt`).
- Why this level: a one-line wrapper. No agent can prevent the host from sleeping.

## Rejected

- Shipping on a NOT VERIFIED verdict: this was the human's call, made on purpose and recorded in `idea.md`. The ship stage handled it correctly (row 372).
- 18 done predicates against the skill's 5 to 12 (row 11): all 18 were checked every cycle, and none caused rework.
- The `rd-ssh` versus `rancher-desktop` context as its own lesson: it is a machine detail. It is covered by the `[env]` proposal in 5.
- The Cap's fixed-window burst (400 Pops across a boundary): a design ruling the spec made on purpose. It is flagged for the human in RELEASE.md, not a factory mistake.
- `npm audit` on `@fastify/static` 8: a version detail that will drift.
- The tini `-e 143` and Node-as-PID-1 lesson (ticket 28): too specific to this stack to hold up as a factory rule. It belongs in a Dockerfile checklist only if a second product hits it.
- The adversary that killed processes by pattern in an earlier verify (mentioned in verify-report): it happened once, and the next round's prompt fixed it. Watch for it again before making it a rule.

## What worked

- Separate clones, port ranges, and container prefixes for each adversary. The last rounds had no collisions, and two adversaries found the same failure independently (verify-report, findings 1 and 2), which is good evidence a finding is real.
- `check.sh` was proven red three ways before it was trusted (row 44).
- The diagnose-on-retry prompt produced real diagnoses: laptop sleep (row 80), response size (rows 14, 16), and the ended turn (row 309). Each named the premise that broke and tested it.
- The decision log turned into a usable release note. RELEASE.md's Attention list cites rows for every risk, including the child's photo on Docker Hub (rows 48 to 51).
