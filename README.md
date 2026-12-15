# codeagent

Type an idea. Get a GitHub repository with an issue per ticket and a reviewed pull request per change, a threat model before any code, a verified product, and that product running in dev, QA, and production on your own Kubernetes, promoted by pull request and smoke-tested at every step. You approve four things along the way, by merging pull requests, from a laptop or your phone.

codeagent is a software factory built from Claude Code skills. Its skills are blended from [pstack](https://github.com/cursor/plugins/tree/main/pstack), [superpowers](https://github.com/obra/superpowers), [mattpocock/skills](https://github.com/mattpocock/skills), and [software-factory-agent](https://github.com/pkhamdee/software-factory-agent). Its repository and release workflow follow eshop-infra's, and some of its safeguards come from ideas in [ecc](https://github.com/affaan-m/ecc). [docs/SKILL-MAP.md](docs/SKILL-MAP.md) says what came from where.

## Quickstart

In Claude Code, in this folder:

```
/factory "A web page that shows the current weather for a city, from Open-Meteo."
/factory ideas/inbox/my-idea.md        # or an idea file (see ideas/TEMPLATE.md)
/factory my-idea                       # resume a product after a stop or a crash
/factory status                        # every product, its stage, and what runs where
/factory release my-idea [1.0.0]       # release what is on main now: verify, QA, production PR
/factory hotfix my-idea 0.2.1 "<fix>"   # patch a release series from release/0.x, forward-ported to main
```

Requirements: Claude Code; `git`; `gh` 2.94+ logged in with `repo` and `workflow` scopes; `jq`; the `flux` CLI; and a Kubernetes cluster with Docker beside it, either:

- **a Mac**: Rancher Desktop with Kubernetes on and the `dockerd` engine. Apps are served at `http://<name>.localhost`.
- **a Linux server**: Docker and k3s (with its bundled Traefik). Apps are served on a domain you point at the server, over HTTPS from Let's Encrypt.

Products reach dev before they are verified. On a server, dev is public.

The first deploy installs Flux on the cluster from a private fleet repo it creates (`factory.toml`, `fleet_repo`).

## How it works

```
/factory "<idea>"
  frame ─► ⏸1 brief PR ─► spec ─► ⏸2 spec PR ─► security review ─► ⏸3 security PR ─► tickets
  ─► build, one ticket at a time ─► deploy ─► dev ─► verify ─┬─► ship ─► release candidate ─► QA
              ▲                                              │       ─► ⏸4 prod PR (fleet) ─► prod ─► retro
              └───────────── failures, as issues ────────────┘
```

The `factory` skill is the conductor. It runs in your Claude Code session and does no product work itself. For each stage it starts a fresh `stage-runner` subagent that follows that stage's skill on its own branch. When the runner hands back, the conductor runs the stage's gate (`factory/scripts/gate.sh`, code, not the runner's say-so), then lands the branch on `main` by pull request once CI is green (`land.sh`). A failed gate goes back to a new runner with the reason, up to three times, or until it fails the same way twice in a row; retries start with the `diagnose` skill.

| Stage | Skill | Produces |
| --- | --- | --- |
| research (existing repo only) | `research-codebase` | `research.md`: the code the idea touches, patterns, risks |
| frame | `frame-idea` | `brief.md` with falsifiable Done predicates and every assumption marked |
| spec | `write-spec` | `spec.md` (with UX for UI products), `GLOSSARY.md`, ADRs, a cold-reader review |
| security | `security-architect` seat, `security-review` skill | `security-review.md`: STRIDE threat model, mandatory controls, CLEAR or CRITICAL |
| tickets | `slice-tickets` | a `factory:spec` issue and `factory:ticket` sub-issues with native blocked-by edges; every required security control becomes an acceptance criterion |
| build | `build-ticket` | one ticket test-first on `issue/<n>-<slug>`, reviewed by a fresh `reviewer`, merged when CI is green; the merge closes the issue |
| deploy | `deploy-pipeline` | Dockerfile, Kustomize base and dev/qa/prod overlays, smoke test, runbook with rollback |
| verify | `verify-product` | `verify-report.md` from a fresh clone and the product on dev, adversaries, a new issue per proven failure (back to build) |
| ship | `ship-release` | README, CHANGELOG, `RELEASE.md` with the Attention section you read at checkpoint 4 |
| retro | `retro` | `learnings/<slug>.md`: proposals to improve the factory |

## Your four checkpoints are pull requests

Modeled on software-factory-agent's checkpoints, but you answer on GitHub, from anywhere, and the answer stays on the record. At each checkpoint the conductor opens a pull request labelled `factory:checkpoint`, links it, and waits. It never merges one itself, unless you delegated that product's approval on this machine (`delegate_checkpoints` in `factory.local.toml`, for an unattended test run of the factory; `approve.sh` then merges, and says so on the pull request).

| # | The pull request | It shows you |
| --- | --- | --- |
| 1 | `⏸ Checkpoint 1: brief` in the product repo | the why, the first release, the Done predicates, the assumptions marked for your eyes |
| 2 | `⏸ Checkpoint 2: spec` | the design, the decisions you might argue with, the UX, the open rulings |
| 3 | `⏸ Checkpoint 3: security review` | the verdict, each finding, the required controls, the advisories (not built unless you ask) |
| 4 | `⏸ Checkpoint 4: deploy <app> vX.Y.Z to production` in the **fleet** repo | the release note's Attention section, what QA settled, the QA result, the rollback target |

A product that is only files (no script, no form, no data) is **Rigor Static**: it uses the factory's own web server (`skills/factory/static/`), which carries its security review with it. Checkpoints 2 and 3 are then one pull request, there is no deploy stage, and merging it also approves dev and QA.

How you answer (you are the PRs' author, so GitHub's Approve and Request changes buttons are not available to you):

- **Approve: merge the pull request.** At checkpoint 4 the merge is the production deploy: Flux applies it, then the factory tags the release and smoke-tests prod.
- **Revise: comment `/revise <your notes>`.** The stage runs again with your notes, word for word, and pushes the new version to the same pull request.
- **Accept a critical security risk: comment `/accept-risk <reason>`,** then merge.
- **Reject production: comment `/reject <your notes>`,** then close. Your notes become ticket issues, and the product comes back through build, verify, and QA.
- **Stop: close the pull request.**

Your words are recorded verbatim and carried into every later stage's prompt (`carry` in the conductor's library), so a later stage cannot drift from what you said. Between checkpoints the runs decide for themselves and log each ruling; the release note's Attention section collects them for checkpoint 4.

If the conductor's session ends while it waits, `/factory <slug>` resumes from the open pull request.

## Production on your own cluster

```
fleet repo (private) ──► Flux ──► <slug>-dev   <slug>-dev.<app_domain>   follows main
                                 ► <slug>-qa    <slug>-qa.<app_domain>    a release candidate
                                 ► <slug>-prod  <slug>.<app_domain>       a release, after checkpoint 4
```

- **Build once, promote everywhere.** The image for a commit is built once and pushed to a registry inside the cluster. Every environment pins its digest, so QA and prod run the same bytes, and a pruned Docker engine pulls them back.
- **Promotion is a pull request** in the fleet repo that changes one environment's file (`platform/scripts/promote.sh`). Flux applies it; the factory waits for the rollout, runs the product's `deploy/smoke.sh`, and records a GitHub Deployment.
- **One fleet repo, several clusters.** Each cluster syncs its own directory (`fleet_path`), and Flux is installed by fleet pull request, so the fleet's protected `main` never has to be opened for a new cluster.
- **Hostnames are the cluster's, not the product's.** The fleet pins each environment's Ingress host to `app_domain`, so the same product runs at `*.localhost` on a laptop and on a public domain on a server. With `tls_resolver` set, Traefik gets Let's Encrypt certificates and redirects HTTP to HTTPS.
- **Releases** follow the tag-based workflow: `release/N.x`, a candidate `vX.Y.Z-rc.N` for QA, and after your approval `vX.Y.Z` on the same commit. Only a candidate that passed QA can be released. The GitHub Release is a pre-release until prod's smoke test passes.
- **Prod rolls back** when its smoke test fails: by itself, re-testing the old version, or, once the factory has its own GitHub identity, as a pull request for you to approve.
- **A watcher** (`platform/scripts/watch.sh install`: launchd on macOS, a systemd timer on Linux) finishes a production merge when no session is running: it tags, smoke-tests, records, and rolls back without an agent. After that it reruns the smoke test every `prod_check_min` minutes, opens an issue on the product's repo when prod fails twice in a row, and closes it when prod recovers.

See the `platform` skill for the details and the commands that show what runs where.

## Settings

`factory.toml` holds the shared defaults: limits, merge method, the fleet repo, approvers. Each machine's own values (its cluster context, Docker socket, `work_dir`, `fleet_path`, `app_domain`, `tls_resolver`, `registry_mode`) go in `factory.local.toml` beside it, which is not committed and wins over `factory.toml`. [`factory.local.toml.example`](factory.local.toml.example) shows a laptop and a server.

## Driving it from your phone

Run the factory on an always-on machine and start Claude Code's Remote Control in the factory's folder. Then a session from the Claude mobile app gets the `/factory` skill, the stage agents, and the guard, and every checkpoint is a pull request you can review and merge in the GitHub app. Remote Control serves one folder per instance: the factory's one folder covers every product it builds, since each product is a repo the factory clones under `work_dir`.

## Versions, release branches, and hotfixes

The tag-based workflow of eshop-infra: one `release/<major>.x` branch per major series, release candidates `vX.Y.Z-rc.N` for QA, the release `vX.Y.Z` on the very commit QA passed.

- **Versions.** The ship stage picks the next one: a **major** when the release breaks something a user or an operator relies on (each break listed first in the Attention section), a **minor** for new behavior, a **patch** for fixes. A version you name in the idea or in `/factory release` wins. The first major, `1.0.0`, creates `release/1.x`; `release/0.x` stays for patches.
- **`/factory release <slug> [version]`** releases what is on `main` since the last release, without building anything new: dev, verify, ship, candidate, QA, then the production pull request.
- **`/factory hotfix <slug> <X.Y.Z> "<fix>"`** patches an older series without anything new from `main`:
  1. the conductor files a `factory:hotfix` issue;
  2. the fix is built test-first on a branch from `release/<major>.x` and lands there by pull request, with its release note;
  3. `forward-port.sh` cherry-picks every release-branch commit `main` lacks into a pull request to `main` (this one closes the issue);
  4. `release.sh patch` cuts `vX.Y.Z-rc.N` from the release branch alone, and refuses while any fix is missing from `main`;
  5. QA, the production pull request, prod.

  A full candidate from `main` refuses the same way, so a release-branch fix can never be dropped by the next release.

## Safety

- **Who approves.** Only an approver's merges and slash comments count at a checkpoint (`approvers` in `factory.toml`, default you). Give the factory its own GitHub account ([docs/BOT-SETUP.md](docs/BOT-SETUP.md)) and approval becomes something GitHub enforces: the brief, the spec, the security review, and prod pins cannot merge without your review. Until then the factory acts as you, and `bot.sh status` says so.
- **What the factory writes is marked.** Every pull request description, issue, and comment it posts starts with `🤖 codeagent`, so you can tell its words from yours even while it uses your account. The guard refuses an agent's issue or comment without the marker.
- **The guard hook** (`.claude/hooks/guard.py`) knows a factory agent by the `agent_type` Claude Code gives subagents. Factory agents write only in their product clone, `learnings/`, and temp dirs. They cannot push, open, comment on, review, or merge pull requests, tag, release, change repo settings, touch the cluster, read credentials, skip git hooks, mount the whole machine in a container, reach a repository that is not a factory product, write the factory's own files, or start any agent but the review seats. In your own session, a merge goes through `land.sh`, which never merges a checkpoint.
- **The factory runs only reviewed instructions.** It refuses to start a run while `factory.yaml`, `skills/`, `workers/`, `stages/`, `.claude/` or `CLAUDE.md` differs from what is merged on `origin/main`, or while an extra skill, agent, or hook sits there. To try a skill before merging it, start Claude Code with `FACTORY_UNREVIEWED=1 claude`. This does not cover your personal skills and plugins, or `.claude/settings.local.json`.
- **Agent-written scripts run without your credentials.** A product's `check.sh` and smoke test run with an empty home and environment (no `gh` login, no git credentials, no kubeconfig) and a deadline.
- **A check is never weakened to pass it.** The gate refuses a branch that changes an existing check, CI or lint settings, or deletes or skips a test, unless a separate commit says what was wrong with the check. `check.sh` itself is reviewed like product code.
- **Brakes are code**: attempts per stage, an early stop when a stage fails the same way twice, a run budget per product, a stage timeout, one conductor per product (`attempt.sh`, `timer.sh`, `lock.sh`; limits in `factory.toml`).
- **Everything is reviewable on GitHub**: issues, pull requests with CI, the review record of every ticket, the decision log, Deployments, and the fleet repo's history of every promotion and rollback.

The hook is a brake, not a sandbox: it matches commands by pattern, and an agent's own shell is not confined. Each stage is a full agent session and costs accordingly; a small product is dozens of runs.

## Testing the factory itself

```bash
bash tests/run.sh            # the scripts, against a fake gh and local bare remotes
python3 tests/guard_test.py  # the guard's allow and deny cases
```

CI runs both on every pull request, on macOS and on Linux (`.github/workflows/ci.yml`).

```bash
python3 benchmarks/run.py 3                 # a real stage-runner builds each task's ticket, three times
python3 benchmarks/run.py 3 --task envlist  # one task
```

The benchmark answers what those tests cannot: does a changed skill, worker, or model still build well? Each task in `benchmarks/build-ticket/tasks/` is a small ticket on a throwaway product (its seed is in `seeds/`). A task is added when a retro finds a mistake class a build should have caught: `envlist` comes from the system-variables run. The eval runs against a fake GitHub, grades with the build gate and with tests the agent never sees, and adds each case's pass rate, time, and cost to `benchmarks/build-ticket/results.tsv`. It starts Claude, so it costs money and CI does not run it.

## Adding and changing skills

Open Claude Code here and ask, for example: "Adopt pstack's blast-radius skill and use it in verify-product." The `forge-skill` skill checks it for hidden text, network calls, and credential access, copies it from `vendor/`, bends it, wires it in, and tests it. A stage skill's contract with the conductor is its case in `factory/scripts/gate.sh` and its row in the conductor's stage table. Change both sides together.

## Layout

```
factory.yaml               the factory, declared: stages, who runs each, where work goes next, the four checkpoints
stages/<stage>.md          each stage's prompt: the skill to invoke, and its gate
workers/<name>/worker.md   each agent: foreman (the conductor), stage-runner, reviewer, cold-reader,
                           adversary, security-architect, scorer
skills/                    stage skills and discipline skills
skills/factory/            the conductor's procedure and its scripts: provision, branch, worktree, gate,
                           land, checkpoint, release, forward-port, attempt, lock, timer
skills/platform/           production: bootstrap, onboard, promote, watch, where, bot (Flux, k3s or Rancher Desktop)
scorers/<slug>/scorer.md   rubrics a finished run is graded by (advisory)
benchmarks/<suite>/        paid evals: a real stage-runner builds a fixed ticket (benchmarks/run.py)
factory.toml               machine settings and brakes: limits, GitHub owner, approvers, fleet repo
factory.local.toml.example this machine's settings (cluster, Docker, domain); copy to factory.local.toml
CLAUDE.md                  rules every run follows
.claude/                   what Claude Code loads: skills (a link to skills/), agents/ (written from
                           workers/ by bin/sync-agents), hooks/guard.py (the brake)
tests/                     the factory's own tests (fake gh, bare remotes)
docs/BOT-SETUP.md          give the factory its own GitHub identity
ideas/                     TEMPLATE.md; inbox/ for idea files
learnings/                 what each product taught the factory
vendor/                    upstream skills and the Open Factory Spec, unmodified, with their licenses
docs/SKILL-MAP.md          what was picked, bent, and left out
<work_dir>/                one clone per product, plus _fleet (the fleet repo)
```

## Credits

The skills are adapted from work by Lauren Tan (pstack), Jesse Vincent (superpowers), Matt Pocock (skills), and software-factory-agent, all MIT licensed. The upstream license files are in `vendor/`.
