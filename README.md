# codeagent

Type an idea. Get a GitHub repository with an issue per ticket and a reviewed pull request per change, a threat model before any code, a verified product, and that product running in dev, QA, and production on your local Kubernetes, promoted by pull request and smoke-tested at every step. You approve four things along the way, by merging pull requests.

codeagent is a software factory built from Claude Code skills. Its skills are blended from [pstack](https://github.com/cursor/plugins/tree/main/pstack), [superpowers](https://github.com/obra/superpowers), [mattpocock/skills](https://github.com/mattpocock/skills), and [software-factory-agent](https://github.com/pkhamdee/software-factory-agent). Its repository and release workflow follow eshop-infra's. [docs/SKILL-MAP.md](docs/SKILL-MAP.md) says what came from where.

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

Requirements: Claude Code; `git`; `gh` 2.94+ logged in with `repo` and `workflow` scopes; Rancher Desktop with Kubernetes on (context `rancher-desktop`, the `dockerd` engine); the `flux` CLI; `jq`. The first deploy installs Flux on the cluster from a private fleet repo it creates (`factory.toml`, `fleet_repo`).

## How it works

```
/factory "<idea>"
  frame ─► ⏸1 brief PR ─► spec ─► ⏸2 spec PR ─► security review ─► ⏸3 security PR ─► tickets
  ─► build, one ticket at a time ─► verify ─┬─► deploy ─► dev ─► ship ─► release candidate ─► QA
              ▲                             │                                       ─► ⏸4 prod PR (fleet) ─► prod ─► retro
              └──── failures, as issues ────┘
```

The `factory` skill is the conductor. It runs in your Claude Code session and does no product work itself. For each stage it starts a fresh `stage-runner` subagent that follows that stage's skill on its own branch. When the runner hands back, the conductor runs the stage's gate (`factory/scripts/gate.sh`, code, not the runner's say-so), then lands the branch on `main` by pull request once CI is green (`land.sh`). A failed gate goes back to a new runner with the reason, up to three times; retries start with the `diagnose` skill.

| Stage | Skill | Produces |
| --- | --- | --- |
| research (existing repo only) | `research-codebase` | `research.md`: the code the idea touches, patterns, risks |
| frame | `frame-idea` | `brief.md` with falsifiable Done predicates and every assumption marked |
| spec | `write-spec` | `spec.md` (with UX for UI products), `GLOSSARY.md`, ADRs, a cold-reader review |
| security | `security-architect` seat, `security-review` skill | `security-review.md`: STRIDE threat model, mandatory controls, CLEAR or CRITICAL |
| tickets | `slice-tickets` | a `factory:spec` issue and `factory:ticket` sub-issues with native blocked-by edges; every required security control becomes an acceptance criterion |
| build | `build-ticket` | one ticket test-first on `issue/<n>-<slug>`, reviewed by a fresh `reviewer`, merged when CI is green; the merge closes the issue |
| verify | `verify-product` | `verify-report.md` from a fresh clone, adversaries, a new issue per proven failure (back to build) |
| deploy | `deploy-pipeline` | Dockerfile, Kustomize base and dev/qa/prod overlays, smoke test, runbook with rollback |
| ship | `ship-release` | README, CHANGELOG, `RELEASE.md` with the Attention section you read at checkpoint 4 |
| retro | `retro` | `learnings/<slug>.md`: proposals to improve the factory |

## Your four checkpoints are pull requests

Modeled on software-factory-agent's checkpoints, but you answer on GitHub, from anywhere, and the answer stays on the record. At each checkpoint the conductor opens a pull request labelled `factory:checkpoint`, links it, and waits. It never merges one itself.

| # | The pull request | It shows you |
| --- | --- | --- |
| 1 | `⏸ Checkpoint 1: brief` in the product repo | the why, the first release, the Done predicates, the assumptions marked for your eyes |
| 2 | `⏸ Checkpoint 2: spec` | the design, the decisions you might argue with, the UX, the open rulings |
| 3 | `⏸ Checkpoint 3: security review` | the verdict, each finding, the required controls, the advisories (not built unless you ask) |
| 4 | `⏸ Checkpoint 4: deploy <app> vX.Y.Z to production` in the **fleet** repo | the release note's Attention section, what QA settled, the QA result, the rollback target |

How you answer (you are the PRs' author, so GitHub's Approve and Request changes buttons are not available to you):

- **Approve: merge the pull request.** At checkpoint 4 the merge is the production deploy: Flux applies it, then the factory tags the release and smoke-tests prod.
- **Revise: comment `/revise <your notes>`.** The stage runs again with your notes, word for word, and pushes the new version to the same pull request.
- **Accept a critical security risk: comment `/accept-risk <reason>`,** then merge.
- **Reject production: comment `/reject <your notes>`,** then close. Your notes become ticket issues, and the product comes back through build, verify, and QA.
- **Stop: close the pull request.**

Your words are recorded verbatim and carried into every later stage's prompt (`carry` in the conductor's library), so a later stage cannot drift from what you said. Between checkpoints the runs decide for themselves and log each ruling; the release note's Attention section collects them for checkpoint 4.

If the conductor's session ends while it waits, `/factory <slug>` resumes from the open pull request.

## Production on your laptop

```
fleet repo (private) ──► Flux ──► <slug>-dev   http://<slug>-dev.localhost   follows main
                                 ► <slug>-qa    http://<slug>-qa.localhost    a release candidate
                                 ► <slug>-prod  http://<slug>.localhost       a release, after checkpoint 4
```

- **Build once, promote everywhere.** The image `<slug>:<commit>` is built once per commit on Rancher Desktop's own Docker engine, which k3s uses, so there is no registry and no pull secret. QA and prod run the same image.
- **Promotion is a pull request** in the fleet repo that pins an environment to a commit and image (`platform/scripts/promote.sh`). Flux applies it; the conductor waits for the rollout, runs the product's `deploy/smoke.sh`, and records a GitHub Deployment.
- **Releases** follow the tag-based workflow: `release/N.x`, a candidate `vX.Y.Z-rc.N` for QA, and after your approval `vX.Y.Z` on the same commit with a GitHub Release.
- **Prod rolls back by itself** when its smoke test fails, by a fleet pull request to the previous pin. By hand: `promote.sh <clone> prod v<previous>`.

See the `platform` skill for the details and the commands that show what runs where.

## Versions, release branches, and hotfixes

The tag-based workflow of eshop-infra: one `release/<major>.x` branch per major series, release candidates `vX.Y.Z-rc.N` for QA, the release `vX.Y.Z` on the very commit QA passed.

- **Versions.** The ship stage picks the next one: a **major** when the release breaks something a user or an operator relies on (each break listed first in the Attention section), a **minor** for new behavior, a **patch** for fixes. A version you name in the idea or in `/factory release` wins. The first major, `1.0.0`, creates `release/1.x`; `release/0.x` stays for patches.
- **`/factory release <slug> [version]`** releases what is on `main` since the last release, without building anything new: verify, dev, ship, candidate, QA, then the production pull request.
- **`/factory hotfix <slug> <X.Y.Z> "<fix>"`** patches an older series without anything new from `main`:
  1. the conductor files a `factory:hotfix` issue;
  2. the fix is built test-first on a branch from `release/<major>.x` and lands there by pull request, with its release note;
  3. `forward-port.sh` cherry-picks every release-branch commit `main` lacks into a pull request to `main` (this one closes the issue);
  4. `release.sh patch` cuts `vX.Y.Z-rc.N` from the release branch alone, and refuses while any fix is missing from `main`;
  5. QA, the production pull request, prod.

  A full candidate from `main` refuses the same way, so a release-branch fix can never be dropped by the next release.

## Safety

- **The guard hook** (`.claude/hooks/guard.py`) knows a factory agent from your session by the `agent_type` Claude Code gives subagents. Factory agents write only in their product clone, `learnings/`, and temp dirs; they cannot push, open or merge pull requests, tag, release, change repo settings, touch the cluster, or run the conductor's scripts. In your session, a push, merge, release, or `kubectl apply` on a factory product is refused unless it goes through the scripts, which carry the gate, the pull request, and the smoke test.
- **Everything is reviewable on GitHub**: issues, pull requests with CI, the decision log, Deployments, and the fleet repo's history of every promotion and rollback.
- **Limits** in `factory.toml`: attempts per stage, verify cycles, CI and deploy timeouts.

The hook is a brake, not a sandbox. Code a run writes and executes is not inspected. Each stage is a full agent session and costs accordingly; a small product is dozens of runs.

## Adding and changing skills

Open Claude Code here and ask, for example: "Adopt pstack's blast-radius skill and use it in verify-product." The `forge-skill` skill copies from `vendor/`, bends it, wires it in, and tests it. A stage skill's contract with the conductor is its case in `factory/scripts/gate.sh` and its row in the conductor's stage table. Change both sides together.

## Layout

```
factory.toml               work dir, GitHub owner, limits, cluster and fleet settings
CLAUDE.md                  rules every run follows
.claude/skills/factory/    the conductor and its scripts: provision, branch, gate, land, release
.claude/skills/platform/   production: bootstrap, onboard, promote (Flux, Rancher Desktop)
.claude/skills/            stage skills and discipline skills
.claude/agents/            stage-runner, reviewer, cold-reader, adversary, security-architect
.claude/hooks/guard.py     the brake
ideas/                     TEMPLATE.md; inbox/ for idea files
learnings/                 what each product taught the factory
vendor/                    upstream skills, unmodified, with their licenses
docs/SKILL-MAP.md          what was picked, bent, and left out
~/repos/factory-work/      one clone per product, plus _fleet (the fleet repo)
```

## Credits

The skills are adapted from work by Lauren Tan (pstack), Jesse Vincent (superpowers), Matt Pocock (skills), and software-factory-agent, all MIT licensed. The upstream license files are in `vendor/`.
