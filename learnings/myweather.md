# Learnings from myweather

Runs: 15 (frame, spec, security seat, tickets, 7 builds, verify, deploy, ship, retro). Gate failures: 0. Red CI: 0. Verify cycles: 1 (VERIFIED, 0 send-backs). Tickets: 7 done, 0 given up. Checkpoints: 4, all approved first time. Promotions: dev, QA (v0.1.0-rc.1), prod (v0.1.0) all smoke-ok first time.

This was the first run of the skill-conducted factory. Nothing failed a gate. Every class below is something the conductor or a later stage had to catch by hand.

"Row N" means the Nth data row of `products/myweather/.factory/decisions.tsv` (clone: `~/repos/factory-work/myweather`).

## Proposed

### 1. Human rulings and cross-stage facts reach later stages only if the conductor remembers to copy them
- Evidence:
  - At checkpoint 3 the human ruled "advisories A1-A5 and optional controls are not built" (row 25, from the tickets prompt). The conductor's ledger shortened this to `advisories optional`. The deploy runner reads `security-review.md`, not the tickets prompt or `decisions.tsv`. It built A4 (digest pin, row 132), citing the security review. The ship cold reader caught the departure (RELEASE.md Attention item 4).
  - The 5 deploy-stage controls (row 29), the #6 reviewer's note that #10 must cover CSP and referrer-policy on all four 502 kinds (row 56, ledger `note.10`), and the verified cluster egress (ledger `egress.open-meteo`) reached the right runner only because the conductor pasted them into prompts by hand (conductor observation 3).
  - Row 56: the #6 reviewer saw that #10 owned the headers, but nobody wrote that on issue #10, which is the one place the #10 builder reads.
- Fix: structure, plus one skill edit.
  - `lib.sh`: add `carry <clone> <target>`. It prints every ledger `direction.*` value, then every `carry.<target>.*` value, where `<target>` is a stage name or a ticket number.
  - `factory/SKILL.md` §1 prompt template: add the line `Carried forward: <output of carry <clone> <stage or ticket#>>` (omit it when empty). Add to each checkpoint step: "Record the human's words verbatim: `ledger <clone> set direction.<checkpoint> "<their words>"`. Never paraphrase. A paraphrase is how 'not built' became 'optional'." Add to step 1.3: "When a hand-back names a fact a later stage needs, record it as `carry.<stage or ticket#>.<key>`."
  - `build-ticket/SKILL.md`, after the review step: "A review finding or cannot-verify item that another ticket owns goes on that ticket as a comment (`gh issue comment <n> -R <repo>`). The next builder reads issue comments in step 1."
- Why this level: a gate cannot tell whether a runner was told something. A generated template line makes carrying the default. Remembering is what failed here.

### 2. Runners do not know where Docker is
- Evidence: build #5 could not reach Docker. The default context is broken, and only `DOCKER_HOST=unix:///Users/pongsak/.rd/docker.sock` works. The runner fell back to `sandbox-exec` for the no-network proof (row 39). The conductor then added the socket by hand to every later prompt (observation 1). `factory.toml` already holds `docker_host`, but only `deploy-pipeline` reads it.
- Fix: structure. Put `"env": { "DOCKER_HOST": "unix:///Users/pongsak/.rd/docker.sock" }` in `.claude/settings.local.json`, which is machine-specific and not committed. Every Bash call in every runner and seat then inherits it. Also, `provision.sh` should run `DOCKER_HOST=$(cfg docker_host) docker info >/dev/null` at the start and fail with a clear message if Docker is unreachable.
- Why this level: a prose note has to reach every skill that might run docker (build, verify, deploy, ship). An environment variable reaches all of them.

### 3. A runner killed processes by name across the whole machine
- Evidence: build #8's runner ran `pkill -f 'node server.js'` (ledger `retro.note.pkill`). `verify-harness/SKILL.md` already says "never kill by process name", so the prose failed. The conductor added "stop only PIDs you started" to later prompts.
- Fix: structure. In `.claude/hooks/guard.py`, add to the confined-agent `rules` list: `(r"\b(pkill|killall)\b", "killing processes by name (stop only the PIDs you started: save $! and kill that)")`.
- Why this level: the skill text existed and was skipped. Only a hook stops it.

### 4. The release note and checkpoint 4 describe a rollback that a first release does not have, and environment facts from before QA
- Evidence: row 147 and RELEASE.md Attention item 1: `promote.sh` rolls back only to an earlier pin, so a failed v0.1.0 prod smoke test would have stayed in place. `factory/SKILL.md` §10 tells the conductor to show "the rollback path (promote the previous version)", which is false for a first release. Attention item 2 said egress was proven "for dev only". Ship runs before the QA promotion, so by checkpoint 4 QA had already proved it (observation 4).
- Fix: skill edits.
  - `factory/SKILL.md` §10, replace the rollback bullet with: "what prod runs now (`gh api ...`). If prod has never run this product, say plainly: there is no rollback target, and a failed prod smoke test leaves the release in place until a fix-forward. Read the Attention section against the QA result and the ledger, and tell the human which items QA has since settled."
  - `ship-release/SKILL.md`, Attention rules: "State environment facts as of this run, and name the later check that settles each one (for example, 'QA: settled by the rc smoke test the conductor shows at checkpoint 4'). On a first release, say there is no rollback target."
  - Human decision, not proposed as a change: should `promote.sh` respond to a failed first prod release by removing the prod pin (prod goes empty) instead of leaving a failed version serving?
- Why this level: the Attention text is prose by nature. The rollback fact could be a gate (`ship` fails if no prod Deployment exists and Attention does not mention rollback), but that check would be brittle string matching. The skill edit is enough.

### 5. Two skills disagree about `.env.example`
- Evidence: row 139. `slice-tickets/SKILL.md:29` says the walking skeleton's secret scan "refuses to commit `.env` files". The builder wrote it to refuse every `.env*` path. `deploy-pipeline/SKILL.md:49,79` requires a `.env.example`. The deploy runner rightly would not weaken the scan, so the product has no `.env.example`. This will happen on every product.
- Fix: skill edit. In `slice-tickets/SKILL.md:29`, change "refuses to commit `.env` files" to "refuses to commit `.env` and `.env.*` files except `.env.example`".
- Why this level: the scan is product code, written fresh each time from this line. Fixing the line fixes every product.

### 6. The tickets gate can pass a ticket GitHub's list has not indexed yet
- Evidence: conductor observation 5, seen in a test before this run, not in this run. `gate.sh tickets` checks only what `gh issue list` returns, and the list can lag a few seconds behind a just-created issue. A bad ticket that passes the gate costs a whole build run.
- Fix: structure. `slice-tickets` writes the numbers it created, one per line, to `.factory/out/tickets.txt`. `gate.sh tickets` fails if that file is missing, and fails if any number in it is missing from `tickets_json`, retrying 3 times 5 s apart before it fails.
- Why this level: it is a race in the gate itself, so only the gate can close it.

### 7. Hand-backs run past the 15-line contract
- Evidence: conductor observation 6. Several hand-backs were well over 15 lines, which costs the conductor context it is told to keep small.
- Fix: skill edit. In `.claude/agents/stage-runner.md` point 6, replace the free-form description with a fixed template the runner fills: `Did: <one line>` / `Commits: <git log --oneline origin/main..HEAD>` / `Gate: <PASS line or failure>` / `Human eyes: <decision-log rows, by number>` / `Blocks: <none or what>`. Then add: "Anything longer belongs in decisions.tsv. Cite the row."
- Why this level: the hand-back is the agent's final message, and no gate or hook sees it. A fixed template is the strongest lever available.

## Rejected
- The guard blocks even a read-only `grep` of a path containing `promote.sh` (hit in this retro). It happened once and cost nothing; another path got around it. If wanted, a cheap fix is to match only executions (`bash …/x.sh`, or a command that starts with the path).
- The ledger says `verify_cycles=0` while the branch is `factory/verify-1`. This is a naming difference with no effect.
- #10's builder first ruled the headers HTML-only, against the human direction in its own prompt (rows 99, 101, 105). The reviewer caught it in one round. It happened once and the review step worked.
- Harness scripts went in `scripts/` rather than the verify-harness default (row 34). The spec ruled it, which is correct precedence.
- The NetworkPolicy was skipped (row 137) and `check.sh` requires kubectl (row 135). Both are product rulings, logged with their costs, and neither is a factory gap.

## What worked
- The fresh reviewer caught real defects before landing, in 4 of 7 tickets: a server crash on `GET //[` (#5, row 42), credentials echoed in a config error that took 3 rounds to close (#9, rows 90-92), `//nope` routed as `/` (#10, row 104), and a missing readiness wait in VERIFY.md (#11, row 118). As a result, verify found nothing to send back.
- Proofs ran both ways. Tests were red first with counts, check.sh was shown failing (row 40), there was a header negative control (row 102), and a manifest mutation test (row 133). The manifest test turned deploy controls into permanent checks.
- Risk-first slicing put the riskiest ticket (#6, failure classification and body cap) right after the skeleton, and the frontier was then four tickets wide (rows 26-27).
- The cold reader on RELEASE.md and decisions.tsv surfaced the A4 departure and the missing first-release rollback for the human (row 148). It is the only reason class 1 was visible at checkpoint 4.

## Applied (2026-12-02)

All seven proposals were applied in the factory, together with the human's change to checkpoints:

1. `carry` in `factory/scripts/lib.sh`; checkpoint words recorded verbatim as `direction.*`; the runner prompt's "Carried forward" block; reviewers comment findings on the ticket that owns them (`build-ticket`).
2. `DOCKER_HOST` in `.claude/settings.local.json` (machine-local); `provision.sh` fails early when Docker is unreachable.
3. `pkill` and `killall` refused for factory agents in `guard.py`; the runner contract says to stop PIDs. The guard also stops refusing a mere mention of a conductor script (only running one).
4. Checkpoint 4 says plainly when there is no rollback target and what QA settled; `ship-release` states environment facts as of the run; `promote.sh --after-merge` prints `NO ROLLBACK TARGET` on a failed first release (the failed version keeps serving; fix forward, as the human has not ruled otherwise).
5. `slice-tickets`: the secret scan allows `.env.example`.
6. `gate.sh tickets` checks every number in `.factory/out/tickets.txt`, retrying while GitHub's list catches up.
7. A fixed six-line hand-back template in `stage-runner.md`.

Also from the human: checkpoints are pull requests (merge, `/revise`, `/accept-risk`, `/reject`, close), read by `factory/scripts/checkpoint.sh`; production approval is the fleet promotion PR (`promote.sh prod --open`, then `--after-merge`). A QA failure is triaged (product, deployment, environment) by a `diagnose` runner, the conductor files the issue itself for a product defect, and failed candidates per version are capped at `max_attempts`.
