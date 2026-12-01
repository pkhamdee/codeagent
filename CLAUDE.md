# codeagent

An idea-to-release software factory. A human drops ideas in `ideas/inbox/`. `bin/factory run` carries each one through seven stages in its own GitHub repository, worked from a local clone under `work_dir` (`~/repos/factory-work/<slug>/` by default). Each stage is one fresh headless run that follows one skill, on a branch the orchestrator checked out. The orchestrator checks a gate after every run, in code, then lands the branch on `main` through a pull request.

```
frame -> spec -> tickets -> build (one run per ticket) -> verify -> ship -> retro
```

## Where things live

- `bin/factory` is the orchestrator. It owns `<clone>/.factory/state.json` (not committed), and every GitHub write that moves code: it creates the repo, pushes branches, opens and merges pull requests (after CI is green), cuts `release/N.x`, pushes `vX.Y.Z` tags, and publishes GitHub Releases. Agents never do those.
- `.claude/skills/` holds the skills this factory uses. Each is blended from the sources in `vendor/`. `docs/SKILL-MAP.md` says what came from where and why.
- `.claude/agents/` holds the three fresh-context seats: `cold-reader`, `reviewer`, `adversary`.
- `vendor/` is a verbatim copy of the upstream skills. Read it, never edit it. `bin/sync-upstream` refreshes it.
- `<clone>/.factory/` holds one product's pipeline record, committed to the product repo: `idea.md`, `brief.md`, `spec.md`, `check.sh`, `VERIFY.md`, `evidence/`, `verify-report.md`, `RELEASE.md`, `decisions.tsv`.
- Tickets are GitHub issues in the product's repo: one `factory:spec` parent, and `factory:ticket` sub-issues with native blocked-by edges. A ticket is built on `issue/<n>-<slug>` and closed by the pull request that merges it. Branches, labels, and the release flow follow `pkhamdee/eshop-infra`'s `docs/git-workflow.md`.
- `learnings/` holds what each finished product taught the factory, as proposals for the human.

## Rules for a factory run

A factory run is a session the orchestrator started. Its prompt names the product clone, the GitHub repository (`GH_REPO` is set to it), the branch, the stage, and the gate.

1. **Rulings, not stalls.** Nobody answers questions. When the idea, the spec, or the ticket leaves something open, decide it, and log the ruling with what it costs if wrong. The spec outranks a ticket, the brief outranks the spec, and the idea outranks the brief.
2. **Four things stop you, and only these.** An irreversible or destructive operation. A security-sensitive action. A side effect beyond your product's GitHub issues and your branch's commits (a push, a pull request, a tag, a release, a publish, a deploy, another repository, a message to a person). A stage so broken that every path forward is a guess. For any of them, write what you found into the decision log and the stage artifact, and exit without passing the gate.
3. **Evidence before claims.** Say a thing works only after you ran the command that proves it in this run and read its output. The gate reruns the proof anyway.
4. **Never weaken a check to pass it.** A failing test, `check.sh`, or done predicate changes only when it is wrong, in its own commit that says why.
5. **Stay inside the product repo and on your branch.** Write only under the product clone, `learnings/`, or a temp dir. Commit on the branch your prompt names and never push: the orchestrator lands it. On GitHub, touch only your product's issues. A hook enforces this.
6. **Log decisions as you go** with the `decision-log` skill. One row per fork, ruling, revert, or verified unit.
7. **Fresh seats get file paths, not pasted context.** A subagent you start never starts another.
8. **Read `principles` before design or review work**, and read the leaf file for any principle you apply.

## Rules for a human session in this repo

- To add or change a skill, use the `forge-skill` skill. It covers adopting one from `vendor/` and writing a new one.
- A skill that a stage depends on has a contract with `bin/factory`: the gate reads specific files and lines. Change both together. The contract is the `GATE_TEXT` table in `bin/factory`.
- Keep `docs/SKILL-MAP.md` current when a skill is added, removed, or re-sourced.
