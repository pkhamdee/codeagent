# codeagent

Put an idea in. Get back a GitHub repository with an issue per ticket, a reviewed pull request per change, and a tagged, documented, verified release, with a note that tells you what to check.

codeagent is a software factory built on Claude Code. Its skills are blended from three collections: [pstack](https://github.com/cursor/plugins/tree/main/pstack), [superpowers](https://github.com/obra/superpowers), and [mattpocock/skills](https://github.com/mattpocock/skills). [docs/SKILL-MAP.md](docs/SKILL-MAP.md) says what came from where.

## Quickstart

```bash
bin/factory add "A CLI that turns a CSV file into a Markdown table. Python, standard library only."
bin/factory add ideas/my-bigger-idea.md      # or a markdown file
bin/factory run                              # works every idea until released or blocked
bin/factory status
```

Each idea becomes its own GitHub repository (private, `<your gh user>/<slug>` unless the idea names one), cloned under `~/repos/factory-work/<slug>/`. Watch it on GitHub: the tickets are issues, every change is a pull request, and the release is a GitHub Release whose notes tell you what to check first.

Requirements: the `claude` CLI, `git`, the `gh` CLI 2.94 or newer logged in with `repo` and `workflow` scopes (`gh auth login`), and Python 3.11 or newer.

## How it works

```
idea -> frame -> spec -> tickets -> build -> verify -> ship -> retro
                                      ^         |
                                      +---------+   failures come back as issues
```

Every stage that changes the repo runs on its own branch and lands through a pull request, the multi-branch flow of `pkhamdee/eshop-infra` (`docs/git-workflow.md`):

```
factory/frame, factory/spec, factory/tickets ─┐
issue/<n>-<slug>  (one per ticket issue) ─────┼─ PR (CI green) ─► main
factory/verify-<cycle>, factory/ship ─────────┘                    │
                                         release/N.x ◄─ merge of main, tag vX.Y.Z ─► GitHub Release
```

The orchestrator owns every step that moves code on GitHub: it pushes the branch, opens the pull request, waits for every CI check, squash-merges, and deletes the branch. Agents commit on the branch they were given and work the issues. A new repo gets a "Protect main" ruleset (pull requests only, no force push, no deletion); GitHub Free does not enforce rulesets on private repos, so there the factory warns and keeps to pull requests by its own rules.

| Stage | Skill | Produces | Gate the orchestrator checks |
| --- | --- | --- | --- |
| frame | `frame-idea` | `brief.md` with falsifiable "Done means" predicates and every assumption marked | Required sections, at least one predicate |
| spec | `write-spec` | `spec.md`, `GLOSSARY.md`, ADRs, a cold-reader review | Required sections, review recorded |
| tickets | `slice-tickets` | A `factory:spec` issue with `factory:ticket` sub-issues, native blocked-by edges | Labels, parent, edges, and criteria parse. The first ticket unblocked |
| build | `build-ticket` | One ticket issue built test-first on `issue/<n>-<slug>`, reviewed by a fresh reviewer | `factory:built` label, new commits, clean tree, `check.sh` exits 0, then CI green and merged (closes the issue) |
| verify | `verify-product` | `verify-report.md`, evidence, an issue per proven failure | Fresh verdict. VERIFIED needs no open ticket issues and a green check |
| ship | `ship-release` | README, changelog, `RELEASE.md` with the version | Version named, no such tag yet, green check; then `release/N.x`, tag, GitHub Release |
| retro | `retro` | `learnings/<slug>.md`, proposals to improve the factory | None |

Three ideas hold it together:

1. **One fresh run per unit of work.** Each stage, and each ticket, is a separate headless `claude -p` session. A run's only memory is the product repo and its GitHub issues: the spec, the tickets, the decision log, git. Nothing depends on a long conversation staying coherent.
2. **Gates are code.** After every run, `bin/factory` checks the stage's artifacts and issues, runs the product's `check.sh` itself, and merges only when the pull request's CI is green. A run cannot pass by saying it passed. A failed gate goes back to a new run with the reason, and that run starts with the `diagnose` skill.
3. **Decisions instead of questions.** Runs never wait for you. Whatever you left open, the run decides and logs with what it costs if wrong. The release note's Attention section collects those for you.

## Feeding it ideas

An idea is a markdown file. See [ideas/TEMPLATE.md](ideas/TEMPLATE.md).

```markdown
---
title: csv2md
repo: your-user/csv2md
---
What you want, in your own words. Say what you care about. The factory decides the rest.
```

- `bin/factory add` writes the file into `ideas/inbox/`. You can also drop files there yourself.
- `bin/factory run --jobs 3` works three ideas at once. Each has its own repo, so they do not collide.
- `bin/factory run --watch` keeps running and picks up new inbox files.
- `bin/factory run --until spec` stops after a stage, so you can read the brief and spec before paying for the build. Run again to continue.
- `bin/factory run my-slug` works one product.

- `repo:` names the GitHub repository. Leave it out for `<your gh user>/<slug>`. A missing repo is created private (`private = false` in `factory.toml` for public). An existing repo is cloned, and the idea lands in it by pull request, so you can point an idea at a product you already have.

The more you say in the idea, the fewer assumptions the factory makes. To steer mid-flight, between stages edit `.factory/brief.md` or `spec.md` by pull request, or edit, close, or add `factory:ticket` issues on GitHub.

## What "release" means

A release is what `pkhamdee/eshop-infra` calls the tag-based release workflow, without its QA and sign-off steps: the ship stage's pull request (README, changelog, release note) merges to `main`, then the orchestrator creates `release/<major>.x` from `main` (or merges `main` into it, as one merge whose tree is exactly `main`'s), pushes an annotated tag `vX.Y.Z` on it, and publishes a GitHub Release with `RELEASE.md` as its notes. Read that release first.

Deploys, package publishes, secrets, and making a repo public are never done by the factory. The release note lists the commands left for you.

## When it stops

A product stops, and waits for you, when:

- a stage fails its gate 3 times,
- no buildable ticket is left (the rest were given up on or are blocked by one that was),
- verification sends it back to build 3 times,
- it has used 60 runs.

It writes `.factory/BLOCKED.md` in the clone with the reason. A ticket it gives up on gets the `factory:gave-up` label and a comment with the last failure, and its branch is kept. Other ideas keep going. Fix the cause, then:

```bash
bin/factory unblock my-slug
bin/factory run my-slug
```

`bin/factory log my-slug` prints the decision trail and every gate result. The limits are in [factory.toml](factory.toml).

## Safety

Runs are unattended, so three things limit them:

- **Permissions.** Runs use `--permission-mode acceptEdits` with an explicit tool list. Change it in `factory.toml`.
- **A guard hook** (`.claude/hooks/guard.py`), active only in factory runs. It refuses writes outside the product clone, `learnings/`, and temp dirs. It refuses `sudo`, deleting `/` or your home directory, piping downloads into a shell, infrastructure commands, publishes, and deploys. It refuses `git push`, tags, and every `gh` command that opens or merges a pull request, makes a release, or changes repo settings: those belong to the orchestrator. It refuses `gh` on any repository but the product's.
- **Budgets.** Attempt caps, a run cap, a timeout per run, and an optional dollar cap per run.

The hook is a brake, not a sandbox. It matches commands by pattern, and the code a run writes and executes is not inspected. A build step can still install packages and run their scripts. For ideas you do not fully trust, or for long unattended batches, run the factory inside a container or a VM.

Cost is real. Every run is a full agent session, and a product needs at least one run per stage plus one per ticket (my estimate for a small product is 10 to 25 runs, not yet measured). Start with `--until spec` on a new kind of idea, and set `max_budget_usd`.

## Adding and changing skills

The skills are in `.claude/skills/`. The upstream originals are in `vendor/`, unmodified, as a shelf to pull from.

Open Claude Code in this folder and ask:

- "Adopt pstack's blast-radius skill and use it in verify-product."
- "Write a new skill for database migrations and wire it into build-ticket."
- "Apply the proposals in learnings/csv2md.md."

The `forge-skill` skill handles each: it copies from `vendor/`, removes the parts that wait for a human, rewires the references, registers the skill with the pipeline, and tests it. `bin/sync-upstream` refreshes `vendor/` when the upstream repos change.

Stage skills have a contract with the orchestrator: the gate reads specific files and lines. The contract is the `GATE_TEXT` table in `bin/factory`. Change both sides together.

## Layout

```
bin/factory            orchestrator: state machine, gates, parallel ideas
bin/sync-upstream      refresh vendor/ from the three upstream repos
factory.toml           model, permissions, limits
CLAUDE.md              rules every run follows
.claude/skills/        7 stage skills and 12 discipline skills
.claude/agents/        fresh-context seats: reviewer, adversary, cold-reader
.claude/hooks/guard.py the brake for unattended runs
ideas/inbox/           drop ideas here
~/repos/factory-work/  one clone per idea, of its own GitHub repo (work_dir in factory.toml)
learnings/             what each product taught the factory
vendor/                upstream skills, unmodified, with their licenses
docs/SKILL-MAP.md      what was picked, bent, and left out
```

## Credits

The skills here are adapted from work by Lauren Tan (pstack), Jesse Vincent (superpowers), and Matt Pocock (skills), all MIT licensed. Their license files are in `vendor/`.
