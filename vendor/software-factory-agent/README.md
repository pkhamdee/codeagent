# Software Factory

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

A Claude Code project configuration that replaces vibe coding with a structured agent pipeline. One developer runs the chain; specialized agents handle market research, product scoping, UX design, security, implementation, testing, validation, and deployment — each in its own clean context window with only the tools it needs.

The chain has two modes: **discovery** (up to 12 agents, for new products or major initiatives) and **feature** (9 agents, for incremental work on an existing product).

---

## The pipeline

### Discovery mode (new product or major initiative)

```
Market Researcher → Product Manager → UX Designer
                                            ↓
                                    APPROVE discovery
                                            
→ Codebase Researcher → Story Writer → Spec Writer → Security Architect
                           ↑               ↑               ↑
                      APPROVE story   APPROVE brief   APPROVE if Critical

→ Backend Builder → Frontend Builder → Test Verifier → Validator → DevOps Engineer → PR
                                                                          ↑
                                                                     APPROVE PR
```

### Feature mode (incremental work on an existing product)

```
Codebase Researcher → Story Writer → Spec Writer → Security Architect
                           ↑               ↑               ↑
                      APPROVE story   APPROVE brief   APPROVE if Critical

→ Backend Builder → Frontend Builder → Test Verifier → Validator → DevOps Engineer → PR
                                                                          ↑
                                                                     APPROVE PR
```

---

## The agents

### Discovery agents *(discovery mode only)*

| # | Agent | Responsibility | Tools |
|---|-------|---------------|-------|
| 1 | **Market Researcher** | Validates the market opportunity: problem statement, target customer segments, competitor landscape, top use cases, and market risks. Never invents data — surfaces open questions. | Read |
| 2 | **Product Manager** | Defines MVP scope (MoSCoW-prioritised, Must Have ≤ 5), primary user journey, pricing model recommendation, and success metrics. Grounds every decision in the Market Research Report. | Read |
| 3 | **UX Designer** | Produces page inventory, navigation structure, user flows (happy path + error paths), ASCII wireframes for key screens, dashboard/report layouts, and a component inventory. | Read |

### Engineering agents

| # | Agent | Responsibility | Tools |
|---|-------|---------------|-------|
| 4 | **Codebase Researcher** | Maps files, patterns, and risks before anything is built. Receives the PM's refined scope in discovery mode, raw feature description in feature mode. Never guesses — surfaces open questions. | Read, Grep, Glob |
| 5 | **Story Writer** | Turns the feature idea into a user story with acceptance criteria, edge cases, and out-of-scope items. Uses the Product Brief and UX Design Document as scope authority when discovery ran. | Read |
| 6 | **Spec Writer** | Turns the approved story into a complete technical brief: data model, API, frontend, jobs, file list. Uses the UX Design Document as the source of truth for frontend scope when discovery ran. | Read, Grep, Glob |
| 7 | **Security Architect** | STRIDE threat model on the approved design. Produces a mandatory security controls list for builders. | Read, Grep, Glob |
| 8 | **Backend Builder** | API routes, services, migrations, background jobs, unit tests. Backend files only. | Read, Edit, Write, Bash |
| 9 | **Frontend Builder** | Components, pages, hooks, UI tests. Consumes the backend API contract exactly and the UX Design Document when discovery ran. Frontend files only. | Read, Edit, Write, Bash |
| 10 | **Test Verifier** | Acceptance tests against every criterion in the approved user story. Reports pass/fail per criterion. | Read, Edit, Write, Bash |
| 11 | **Implementation Validator** | Compares finished code against story, brief, and security controls. Reports gaps by severity. Read-only. | Read, Grep, Glob |
| 12 | **DevOps Engineer** | CI/CD pipelines for dev/test/qa/staging/prod, env var manifest, promotion strategy, rollback. Pipeline files only. | Read, Edit, Write, Bash |

---

## Human checkpoints

### Discovery mode (4 checkpoints)

| Checkpoint | When | What to review |
|-----------|------|----------------|
| **1. Discovery approval** | After UX Designer | Market problem statement, MVP scope, MoSCoW priority, UX flows and wireframes |
| **2. Story approval** | After Story Writer | Is this the right problem? Are the acceptance criteria correct? |
| **3. Brief approval** | After Spec Writer | Is the data model right? Are the API shapes correct? Any unexpected scope? |
| **4. PR review** | After DevOps Engineer | Review the diff, acceptance test results, validator report, secrets to provision |

### Feature mode (3 checkpoints)

| Checkpoint | When | What to review |
|-----------|------|----------------|
| **1. Story approval** | After Story Writer | Is this the right problem? Are the acceptance criteria correct? |
| **2. Brief approval** | After Spec Writer | Is the data model right? Are the API shapes correct? Any unexpected scope? |
| **3. PR review** | After DevOps Engineer | Review the diff, acceptance test results, validator report, secrets to provision |

Security Architect Critical findings create an additional pause in both modes: redesign the brief or accept the risk with a recorded reason.

---

## Usage

### New product or major initiative (full chain)

```
/feature-factory New product: a subscription analytics dashboard for SaaS founders
```

When prompted, type `new`. The chain runs the 3 discovery agents, pauses for combined discovery approval, then continues through all engineering agents.

### Incremental feature work (skip discovery)

```
/feature-factory Build invoice reminders for invoices unpaid for more than 7 days
```

When prompted, type `feature`. The chain skips the discovery agents and goes straight to the Codebase Researcher.

### Revising during discovery

At the discovery checkpoint you can target revisions:
- `revise market` — loops back to Market Researcher, then re-runs PM and UX Designer
- `revise product` — loops back to Product Manager, then re-runs UX Designer
- `revise ux` — loops back to UX Designer only

### Set up or update the CI/CD pipeline standalone

```
/devops-pipeline
/devops-pipeline add staging environment with manual approval gate
/devops-pipeline fix broken deploy to prod
```

---

## Project structure

```
.
├── CLAUDE.md                            # Project memory — stack, commands, rules, agent chain
└── .claude/
    ├── agents/
    │   ├── market-researcher.md         # Step 1 (discovery) — read-only, market validation
    │   ├── product-manager.md           # Step 2 (discovery) — read-only, MVP scope + pricing
    │   ├── ux-designer.md               # Step 3 (discovery) — read-only, wireframes + flows
    │   ├── codebase-researcher.md       # Step 4 — read-only
    │   ├── story-writer.md              # Step 5 — read-only
    │   ├── spec-writer.md               # Step 6 — read-only
    │   ├── security-architect.md        # Step 7 — read-only, STRIDE threat model
    │   ├── backend-builder.md           # Step 8 — backend files only
    │   ├── frontend-builder.md          # Step 9 — frontend files only
    │   ├── test-verifier.md             # Step 10 — test files only
    │   ├── implementation-validator.md  # Step 11 — read-only
    │   └── devops-engineer.md           # Step 12 — pipeline files only
    ├── skills/
    │   ├── feature-factory/SKILL.md     # Orchestrator: chains all agents with checkpoints
    │   ├── build-with-tests/SKILL.md    # Builder standard: patterns, test-alongside, check gate
    │   └── devops-pipeline/SKILL.md     # Standalone pipeline setup and update
    └── hooks/
        └── pre-commit                   # Blocks commits containing .env, .key, .pem, secrets
```

---

## Setup

### 1. Fill in CLAUDE.md

Every `<!-- TODO: -->` marker in `CLAUDE.md` must be replaced with real project details before the factory produces reliable output. The minimum required:

- **Stack** — runtime, framework, database, queue, auth, testing tools
- **Commands** — exact commands to build, test, typecheck, and lint
- **Directory layout** — where source, tests, and infrastructure live
- **Testing mocking policy** — what gets mocked, what hits real infrastructure

The Codebase Researcher reads `CLAUDE.md` on every run. Incomplete rules produce incomplete output. Every time an agent makes a mistake that surprises you, ask whether a rule in `CLAUDE.md` would have prevented it — then add that rule.

### 2. Install the git hook

```bash
git init
ln -sf ../../.claude/hooks/pre-commit .git/hooks/pre-commit
```

The hook scans staged files for `.env`, `.key`, `.pem`, and common secret patterns (private keys, Stripe live keys, GitHub PATs, AWS access keys) and blocks the commit if any are found.

### 3. Run a small feature first

Pick something with a clear, testable acceptance criterion. Run the full chain with `/feature-factory`. Note where the output is vague or wrong. Add the missing context to `CLAUDE.md`. After 3–4 features, the factory knows your codebase conventions and its output improves measurably.

---

## Design principles

**Discovery before code.** For new products, the Market Researcher, Product Manager, and UX Designer validate the problem, define the scope, and design the experience before a single line of code is planned. No code is written against a vague idea.

**One job per agent.** Each agent has a single focused responsibility and its own clean context window. Wrong assumptions do not compound silently across agents — they are surfaced at the point of origin.

**Read-only gates before any code is written.** The discovery agents, Codebase Researcher, Story Writer, Spec Writer, Security Architect, and Validator cannot edit files. Every design decision is made on paper before touching the codebase.

**Hard scope enforcement.** The Backend Builder cannot touch frontend files. The Frontend Builder cannot touch backend files. The DevOps Engineer cannot touch application source. Scope is enforced through each agent's system prompt, not just convention.

**Security at design time.** The Security Architect runs after the brief is approved and before the first builder starts. A threat model on paper costs nothing to fix. A threat model on running code costs a rewrite.

**UX as a first-class input.** When discovery runs, the UX Designer's wireframes and flows flow directly into the Spec Writer (for frontend scope) and the Frontend Builder (for implementation). The UI is designed once, not improvised during development.

**Build once, promote everywhere.** The DevOps Engineer's pipeline builds a single artifact and promotes it through environments. Code is never rebuilt per environment. Staging runs exactly what production will run.

**Coding standards always active.** The Karpathy guidelines embedded in `CLAUDE.md` — think before coding, simplicity first, surgical changes, goal-driven execution — govern every task in this project, not just factory runs. They are not invoked on demand; they are always on.
