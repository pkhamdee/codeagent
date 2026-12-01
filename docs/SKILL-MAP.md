# Skill map

What this factory took from each source, how it was bent, and what was left on the shelf. The unmodified originals are in `vendor/`. Commits are in `vendor/VERSIONS.md`.

## What each source is best at

| Source | Strongest idea | Weakest fit for an unattended factory |
| --- | --- | --- |
| **pstack** (Lauren Tan, Cursor) | Verification as the core of trust. Falsifiable done predicates, proof on the real artifact, decision logs audited later, adversaries whose findings must be proven by a run, and a set of short design principles. | Written for Cursor: model slugs, cloud agents, `.cursor/` paths, cross-vendor panels. |
| **superpowers** (Jesse Vincent) | Process discipline that survives pressure. Fresh subagent per task, review as a gate, a capped fix loop, ledgers that survive context loss, "rulings, not stalls", excuses tables. | Hard gates that wait for a human to approve the design and the plan. |
| **mattpocock/skills** (Matt Pocock) | The shape of the work. Specs as user stories plus decisions, tracer-bullet tickets with blocking edges and a frontier, GitHub issues with native dependencies, seams for tests, a glossary, and the software-factory vocabulary (runs never wait for a human, brakes before accelerators). | Interview-driven: grilling and ticket quizzes assume the human is present. |

The repository workflow is not from a skill collection. It follows `pkhamdee/eshop-infra` (`docs/git-workflow.md`, `docs/agents/issue-tracker.md`): one issue per task, an `issue/<n>-<slug>` branch per issue, a pull request into a protected `main` that merges when its checks are green, and releases as annotated `vX.Y.Z` tags on `release/N.x`. The factory leaves out its release candidates, QA promotion, and sign-off.

## The blend in one paragraph

Matt Pocock's skills give the pipeline its artifacts: brief, spec, glossary, tickets as a graph. Superpowers gives each stage its discipline: fresh context per unit of work, review by a seat that owes the author nothing, fix loops with a cap, a ruling instead of a question. pstack gives the pipeline its standard of proof: done is a predicate checked on the real product, every decision leaves a row with evidence, and adversaries get a turn before release. The one thing none of them has is in `bin/factory`: the gates are code, so a run cannot pass a stage by saying it did.

## The main bend: no human in the loop

All three sources stop to ask the human at design time. This factory replaces each stop:

| Upstream stop | Replacement here |
| --- | --- |
| Brainstorming questions, grilling rounds | `frame-idea` works the same design tree but answers each question itself, and records every answer that was not in the idea under Assumptions with its cost if wrong. |
| "Approve the design doc" hard gate | The `cold-reader` seat reads the spec as a builder. The orchestrator's gate checks the spec's structure. |
| "Does the ticket breakdown look right?" quiz | `slice-tickets` self-check, and a gate that validates status lines, blocking edges, and acceptance criteria. |
| "Should I continue?" between tasks | One headless run per ticket. The orchestrator continues. |
| Human review before merge | `reviewer` seat per ticket, `check.sh` run by the orchestrator, the pull request's CI, then `verify-product` and `interrogate` on the whole. The orchestrator merges. |
| Human reads the result | `RELEASE.md` Attention section, built from the decision log and checked by a cold reader. |

The human's judgment moves to two places: the idea file before the run, and the release note after it.

## Skill by skill

### Stage skills

| Skill | Sources | What was bent |
| --- | --- | --- |
| `frame-idea` | superpowers `brainstorming`; mattpocock `grilling`; pstack `figure-it-out` | The interview is run against the idea, not the human. Adds the falsifiable Done predicates the verify stage checks. |
| `write-spec` | mattpocock `to-spec`, `domain-modeling`; pstack `architect`; superpowers builder check and `writing-plans` | Spec goes to a file instead of an issue tracker. Adds Global constraints, Review focus, and a Verification map from predicates to proof. |
| `slice-tickets` | mattpocock `to-tickets` and its GitHub issue-tracker doc; superpowers `writing-plans`; pstack `figure-it-out` | Tickets are GitHub issues: sub-issues of one spec issue, with native blocked-by edges and labels the gate reads. The first ticket must deliver `check.sh`, the CI workflow, and `VERIFY.md` before any feature. |
| `build-ticket` | superpowers `subagent-driven-development`, `verification-before-completion`; mattpocock `implement-spec`, `tdd` | The run itself is the fresh implementer, so only the reviewer is a subagent. Fix loop capped at 3 rounds. Works on the issue's branch; the orchestrator lands it by pull request. No parallel implementers inside one product. |
| `verify-product` | pstack `figure-it-out`, `create-verification-skill`, `interrogate`; superpowers `verification-before-completion` | Verifies a fresh clone of `main` from GitHub using the README only. Failures become ticket issues, which sends the product back to build. |
| `ship-release` | superpowers `finishing-a-development-branch`; pstack `show-me-your-work`, `technical-writing`; eshop-infra's tag-based release workflow | Prepares the release on a branch. The orchestrator merges it, cuts `release/N.x`, tags, and publishes the GitHub Release. Deploys and package publishes stay with the human. |
| `retro` | pstack `reflect`, `correct`; mattpocock `retro` | Writes proposals to `learnings/`. Never edits a skill. |

### Discipline skills

| Skill | Sources | What was bent |
| --- | --- | --- |
| `principles` | pstack `principle-*` (24 leaves, unchanged) | One index skill with leaves, instead of 24 entries in the skill list. |
| `decision-log` | pstack `show-me-your-work`; superpowers ruling format | Always committed, always at `.factory/decisions.tsv`. Transcript audit and cross-vendor review dropped. |
| `tdd-loop` | mattpocock `tdd`; superpowers `test-driven-development`; pstack test principle | Seams come from the spec instead of being agreed with the user. |
| `diagnose` | mattpocock `diagnosing-bugs`; superpowers `systematic-debugging`; pstack `attack-the-premise`, `fix-root-causes` | The orchestrator sends every retry here first. A failed gate is treated as the bug. |
| `review-change` | superpowers `task-reviewer-prompt`; mattpocock `code-review` | One reviewer covers both axes. |
| `interrogate` | pstack `interrogate` | Three angles on one model instead of three vendors. |
| `arena` | pstack `arena` | Cross-vendor judge dropped. Candidates get different starting constraints instead. |
| `verify-harness` | pstack `create-verification-skill` | Produces a doc in the product, not a generated skill. |
| `prototype` | mattpocock `prototype`; superpowers spike rule | Lives under `.factory/prototypes/`. |
| `domain-model` | mattpocock `domain-modeling` | Questions to the human removed. |
| `writing` | pstack `technical-writing`, `unslop` | Condensed, with the originals as references. |
| `forge-skill` | superpowers `writing-skills`; mattpocock `writing-for-agents`; pstack `correct` | Adds the adopt-from-vendor steps and the wiring contract with `bin/factory`. |

### Seats

| Agent | Source |
| --- | --- |
| `reviewer` | superpowers task reviewer |
| `adversary` | pstack interrogate brief |
| `cold-reader` | superpowers builder check, pstack trail review |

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
| superpowers `using-superpowers` and its SessionStart hook | Forces skill checks on every message. Here the orchestrator names the skill in the prompt. |
| superpowers `executing-plans`, `dispatching-parallel-agents`, `using-git-worktrees` | The orchestrator replaces them: one ticket per run, one repo per idea. |
| superpowers `receiving-code-review`, `requesting-code-review` | Folded into `build-ticket` and `review-change`. |
| superpowers `diagnosing-superpowers` | Diagnoses superpowers sessions specifically. `retro` covers the idea. |
| mattpocock `wayfinder`, `triage`, `to-questionnaire`, `handoff` | Need an issue tracker or a human to answer. |
| mattpocock `improve-codebase-architecture`, `codebase-design` | For an existing codebase. Good candidates for a maintenance loop. |
| mattpocock `software-factory` | A vocabulary for designing a factory. It shaped `bin/factory` (runs never wait, brakes first, one answer to "what stops two runs doing the same work"). |
| mattpocock `misc/*`, writing skills, `teach` | Out of scope. |
