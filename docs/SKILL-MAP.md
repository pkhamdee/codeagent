# Skill map

What this factory took from each source, how it was bent, and what was left on the shelf. The unmodified originals are in `vendor/`. Commits are in `vendor/VERSIONS.md`.

## What each source is best at

| Source | Strongest idea | Weakest fit for this factory |
| --- | --- | --- |
| **pstack** (Lauren Tan, Cursor) | Verification as the core of trust. Falsifiable done predicates, proof on the real artifact, decision logs audited later, adversaries whose findings must be proven by a run, and a set of short design principles. | Written for Cursor: model slugs, cloud agents, `.cursor/` paths, cross-vendor panels. |
| **superpowers** (Jesse Vincent) | Process discipline that survives pressure. Fresh subagent per task, review as a gate, a capped fix loop, ledgers that survive context loss, "rulings, not stalls", excuses tables. | Hard gates that wait for a human to approve the design and the plan. |
| **mattpocock/skills** (Matt Pocock) | The shape of the work. Specs as user stories plus decisions, tracer-bullet tickets with blocking edges and a frontier, GitHub issues with native dependencies, seams for tests, a glossary, and the software-factory vocabulary (brakes before accelerators). | Interview-driven: grilling and ticket quizzes assume the human is present for every question. |
| **software-factory-agent** (pkhamdee) | The run as a chain of single-job agents conducted by a skill, with the handoffs written in that skill. A security architect before any code. A DevOps engineer that makes the result deployable: environment manifest, build once and promote, health checks, rollback. Four human checkpoints. | Builders split by layer (backend, frontend), every agent's full output pasted to the next, gates in prose, and the human opens the PR. |

The Open Factory Spec (warpdotdev/open-factory-spec v0.2.0, a format for declaring agent factories; pinned in `vendor/open-factory-spec/`) is not a skill collection either. It gives this repository its layout: `factory.yaml` with the blueprint (the stages, their workers, their transitions, and the four checkpoints as human gates), `stages/<stage>.md`, `workers/<name>/worker.md`, `skills/`, `scorers/<slug>/scorer.md`, and `benchmarks/<suite>/`. `tests/contract_test.py` checks `gate.sh`, the skills, the workers, the guard and this map against `factory.yaml`, and `tests/spec_test.py` validates the files against the spec's schemas. What the spec has no place for sits under `x-` keys or beside it: a stage's branch, gate and pull request title (`x-codeagent` on the stage), the tools a worker may use (`x-claude-code`), and the machine settings and brakes (`factory.toml`, where `check_config` in `factory/scripts/lib.sh` refuses an unknown key). Claude Code loads skills and subagents only from `.claude/`, so `.claude/skills` is a link to `skills/` and `bin/sync-agents` writes `.claude/agents/` from `workers/`. Three things differ from the spec: the next stage is decided by code (a gate script, a checkpoint's answer), with the blueprint's transitions describing it; there are no runners, since workers run in Claude Code on this machine; and a benchmark task starts from a seed folder, not a pinned commit of a repository.

GitHub's "How do you build securely when AI is writing more of the code?" (December 2026) is the source of the static scan. It runs security checks in layers: a review of your own change, a scanner plus AI review on every pull request, a scan of code nobody touched lately, and a deeper look before a release. The factory had the AI layers already: two planted holes (an injection and a missing ownership check) were caught as Critical by the existing reviewer, so its rules were left alone. It had no scanner. `factory/scripts/sast.sh` runs Semgrep CE (CodeQL needs a paid licence on private repositories) on what a branch adds, in the build gate, and on the whole repository before feature-mode research and in the ship gate. The product cannot quiet it: its `.semgrepignore` and `nosemgrep` comments are ignored.

The repository workflow is not from a skill collection. It follows `pkhamdee/eshop-infra` (`docs/git-workflow.md`, `docs/agents/issue-tracker.md`): one issue per task, an `issue/<n>-<slug>` branch per issue, a pull request into a protected `main` that merges when its checks are green, and releases as annotated `vX.Y.Z` tags on `release/N.x`. The factory takes its release candidates, promotion by pull request, and smoke tests recorded as GitHub Deployments, and replaces its sign-off pull request with checkpoint 4 in the conductor.

## The blend in one paragraph

Matt Pocock's skills give the pipeline its artifacts: brief, spec, glossary, tickets as a graph. Superpowers gives each stage its discipline: fresh context per unit of work, review by a seat that owes the author nothing, fix loops with a cap, a ruling instead of a question. pstack gives the pipeline its standard of proof: done is a predicate checked on the real product, every decision leaves a row with evidence, and adversaries get a turn before release. software-factory-agent gives the run its shape: a conductor skill that hands each step to a fresh agent, a security review on paper, a path to production, and the human checkpoints. The factory adds what none of them has: the gates are code (`factory/scripts/gate.sh`), so a run cannot pass a stage by saying it did, and production is a real cluster reached only by pull request.

## The main bend: four checkpoints, rulings in between

software-factory-agent stops for the human four times, and the other sources stop at every question. This factory keeps software-factory-agent's four stops and replaces every other one with a ruling the run logs:

| Upstream stop | Here |
| --- | --- |
| Brainstorming questions, grilling rounds | `frame-idea` answers each question itself and marks every answer that was not in the idea. The human reviews the result at checkpoint 1 (brief). |
| "Approve the design doc" / "approve brief" | The `cold-reader` seat reads the spec as a builder first; then checkpoint 2 (spec). |
| Security critical findings | The `security-architect` seat; checkpoint 3 (revise the spec, or accept the risk with a reason). |
| "Does the ticket breakdown look right?" quiz | `slice-tickets` self-check and a gate that validates labels, parents, blocking edges, and acceptance criteria. No stop. |
| "Should I continue?" between tasks | One fresh `stage-runner` per ticket. The conductor continues. |
| Human review before merge | `reviewer` seat per ticket, `check.sh` run by the gate, the pull request's CI. The conductor merges. |
| "Approve the PR" / sign-off | Checkpoint 4 (production), after the release candidate passed QA, with the release note's Attention section in front of the human. |

## The second bend: the conductor is a skill, the gates are code

software-factory-agent's conductor is prose: "wait for all checks passing". Ours is a skill too (`factory`), but every gate is a script whose exit code decides, landing is a script that waits for CI, and promotion is a script that waits for Flux and a smoke test. The skill decides what happens next; the scripts make sure it really happened. Handoffs carry file paths, issue numbers, and pull request numbers, never pasted documents, so the conductor's context stays small over a long run.

## Skill by skill

### Stage skills

| Skill | Sources | What was bent |
| --- | --- | --- |
| `factory` | software-factory-agent `feature-factory`; this factory's earlier `bin/factory`; eshop-infra release workflow | The conductor: stage order, handoffs, four checkpoints, retries, production. Its scripts are the gates, landing, and releases. |
| `research-codebase` | software-factory-agent `codebase-researcher` | Runs only when the idea targets an existing repo; writes `.factory/research.md`. |
| `frame-idea` | superpowers `brainstorming`; mattpocock `grilling`; pstack `figure-it-out` | The interview is run against the idea, not the human, who approves the result at checkpoint 1. Adds the falsifiable Done predicates the verify stage checks. |
| `write-spec` | mattpocock `to-spec`, `domain-modeling`; pstack `architect`; superpowers builder check and `writing-plans`; software-factory-agent `ux-designer` | Spec goes to a file. Adds Global constraints, Review focus, a Verification map, and a UX section for UI products. |
| `security-review` | software-factory-agent `security-architect` | Run by the `security-architect` seat between spec and tickets. Its required controls become acceptance criteria. A CRITICAL verdict stops for the human. |
| `slice-tickets` | mattpocock `to-tickets` and its GitHub issue-tracker doc; superpowers `writing-plans`; pstack `figure-it-out` | Tickets are GitHub issues: sub-issues of one spec issue, with native blocked-by edges and labels the gate reads. The first ticket must deliver `check.sh`, the CI workflow, a secret scan (software-factory-agent's `pre-commit`), and `VERIFY.md` before any feature. Security controls become criteria. |
| `build-ticket` | superpowers `subagent-driven-development`, `verification-before-completion`; mattpocock `implement-spec`, `tdd` | The run itself is the fresh implementer, so only the reviewer is a subagent. Fix loop capped at 3 rounds. Works on the issue's branch; the conductor lands it by pull request. No parallel implementers inside one product. |
| `verify-product` | pstack `figure-it-out`, `create-verification-skill`, `interrogate`; superpowers `verification-before-completion`; affaan-m/ecc `browser-qa` | Verifies a fresh clone of `main` from GitHub using the README only. Failures become ticket issues, which sends the product back to build. Web UIs also get browser checks: errors, width, keyboard, axe. |
| `deploy-pipeline` | software-factory-agent `devops-engineer`, `devops-pipeline`; eshop-infra | Targets the local platform: Kustomize overlays per environment, images built on the cluster's engine, a smoke test, a runbook with rollback. Never applies anything itself. Its manifests are held to the product's own namespaces and a pod baseline (`factory/scripts/manifests.sh`), because Flux applies them with the cluster's rights. A files-only product (Rigor Static) skips this stage: `factory/scripts/static.sh` installs the server hello-word proved, kept once in `factory/static/`. |
| `ship-release` | superpowers `finishing-a-development-branch`; pstack `show-me-your-work`, `technical-writing`; eshop-infra's tag-based release workflow | Prepares the release on a branch. The conductor cuts a candidate for QA, shows the Attention section at checkpoint 4, then releases and promotes to prod. |
| `platform` | eshop-infra (Flux, promotion PRs, Deployments) | Reference and scripts for the local Rancher Desktop production: bootstrap, onboard, promote with automatic prod rollback. |
| `retro` | pstack `reflect`, `correct`; mattpocock `retro`; Open Factory Spec scorers | Writes proposals to `learnings/`. Never edits a skill. Has each `scorers/<slug>/scorer.md` rubric judged by a `scorer` seat and keeps the grades in `learnings/scores.tsv` (`scripts/score.py`), so lessons rest on numbers that compare across products. |

### Discipline skills

| Skill | Sources | What was bent |
| --- | --- | --- |
| `principles` | pstack `principle-*` (24 leaves, unchanged) | One index skill with leaves, instead of 24 entries in the skill list. |
| `decision-log` | pstack `show-me-your-work`; superpowers ruling format | Always committed, always at `.factory/decisions.tsv`. Transcript audit and cross-vendor review dropped. |
| `tdd-loop` | mattpocock `tdd`; superpowers `test-driven-development`; pstack test principle | Seams come from the spec instead of being agreed with the user. |
| `diagnose` | mattpocock `diagnosing-bugs`; superpowers `systematic-debugging`; pstack `attack-the-premise`, `fix-root-causes` | The conductor sends every retry here first. A failed gate is treated as the bug. |
| `review-change` | superpowers `task-reviewer-prompt`; mattpocock `code-review`; software-factory-agent `implementation-validator` | One reviewer covers both axes, plus the security controls and scope checks. |
| `interrogate` | pstack `interrogate` | Three angles on one model instead of three vendors. |
| `arena` | pstack `arena` | Cross-vendor judge dropped. Candidates get different starting constraints instead. |
| `verify-harness` | pstack `create-verification-skill` | Produces a doc in the product, not a generated skill. |
| `prototype` | mattpocock `prototype`; superpowers spike rule | Lives under `.factory/prototypes/`. |
| `domain-model` | mattpocock `domain-modeling` | Questions to the human removed. |
| `writing` | pstack `technical-writing`, `unslop` | Condensed, with the originals as references. |
| `forge-skill` | superpowers `writing-skills`; mattpocock `writing-for-agents`; pstack `correct` | Adds the adopt-from-vendor steps, a safety review before adoption (`scripts/scan.py`), and the wiring contract with the conductor (`gate.sh`, and the stage in `factory.yaml` with its `stages/<stage>.md`). |

### Workers

Each is `workers/<name>/worker.md`. The foreman is the main session; the others are subagents, and the ones a stage-runner may start are called seats.

| Worker | Source |
| --- | --- |
| `foreman` | software-factory-agent's conductor skill; the Open Factory Spec's foreman. Its procedure is the `factory` skill. |
| `stage-runner` | software-factory-agent's one-job agents, as one generic runner that loads the stage's skill |
| `security-architect` | software-factory-agent `security-architect` |
| `reviewer` | superpowers task reviewer |
| `adversary` | pstack interrogate brief |
| `cold-reader` | superpowers builder check, pstack trail review |
| `scorer` | Open Factory Spec scorers: LLM-as-a-judge with fixed labels and a passing score. Here it grades a finished product's record, not a transcript, and only advises: no gate reads it. |

## Left on the shelf, and why

Still in `vendor/`. Adopt one with `forge-skill` when a real run shows the need.

| Upstream skill | Why it is not in the blend |
| --- | --- |
| pstack `poteto-mode`, `setup-pstack`, `poteto-help` | Cursor-specific routing and model setup. Its autonomy rules and principles were taken into `CLAUDE.md` and `principles`. |
| pstack `swarm` | Cloud fan-out. Parallelism here is across ideas, one repo each. |
| pstack `statechart`, `create-formal-verification-skill`, `maintain-*` | Worth adopting for a product with a real state machine or protocol. Too heavy as a default. |
| pstack `blast-radius`, `benchmark-checklist` | For changing an existing system or reporting a measurement. Good candidates once the factory maintains shipped products. |
| pstack `ketchup`, `recall`, `teach`, `how`, `why`, `reframe`, `sharpen`, `bro` | Conversation aids for a human in the chat. |
| pstack `automations/benny` | Slack triage and repro. The model for a future maintenance loop (bug report in, verified fix out). |
| superpowers `using-superpowers` and its SessionStart hook | Forces skill checks on every message. Here the conductor names the skill in the runner's prompt. |
| superpowers `executing-plans`, `dispatching-parallel-agents`, `using-git-worktrees` | The conductor replaces them: one ticket per run, one repo per idea. |
| superpowers `receiving-code-review`, `requesting-code-review` | Folded into `build-ticket` and `review-change`. |
| superpowers `diagnosing-superpowers` | Diagnoses superpowers sessions specifically. `retro` covers the idea. |
| mattpocock `wayfinder`, `triage`, `to-questionnaire`, `handoff` | Need an issue tracker or a human to answer. |
| mattpocock `improve-codebase-architecture`, `codebase-design` | For an existing codebase. Good candidates for a maintenance loop. |
| mattpocock `software-factory` | A vocabulary for designing a factory. It shaped the conductor (brakes first, one answer to "what stops two runs doing the same work"). |
| software-factory-agent `market-researcher`, `product-manager` | With no human or data in the loop they would invent market facts. `frame-idea` cuts scope instead. |
| software-factory-agent `backend-builder`, `frontend-builder`, `test-verifier` | Layer-by-layer builders and a separate test writer. Here each ticket is a vertical slice built test-first, and `verify-product` proves acceptance. |
| software-factory-agent `post-tool-use` hook, Karpathy guidelines | The decision log and session transcripts cover the first; `principles` covers the second. |
| mattpocock `misc/*`, writing skills, `teach` | Out of scope. |
