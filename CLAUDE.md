# codeagent

An idea-to-production software factory on Claude Code. You type `/factory "<idea>"`. The `factory` skill, the conductor, carries the idea through every stage in its own GitHub repository and then to the local Rancher Desktop cluster. At four checkpoints it opens a pull request and waits: you approve by merging it, revise with a `/revise <notes>` comment, or stop by closing it.

```
frame ─► ⏸ brief PR ─► spec ─► ⏸ spec PR ─► security ─► ⏸ security PR ─► tickets ─► build (one run per ticket)
      ─► deploy ─► dev ─► verify ─► ship ─► release candidate ─► QA ─► ⏸ prod PR (fleet) ─► prod ─► retro
```

## Where things live

The layout follows the Open Factory Spec (`vendor/open-factory-spec/SPEC.md`), so each kind of thing has one place:

- `factory.yaml` declares the factory: the blueprint (every stage, the worker that runs it, where the line goes next, and the four checkpoints as human gates), and the guard as its hook. To see or change how work flows, start here.
- `stages/<stage>.md` is each stage's prompt: the skill its worker invokes, and the gate line.
- `workers/<name>/worker.md` is each agent: `foreman` (the conductor: you, in the main session, following the `factory` skill), `stage-runner` (runs one stage in a fresh context), and the seats `reviewer`, `cold-reader`, `adversary`, `security-architect`, `scorer`.
- `skills/` holds every skill; `scorers/<slug>/scorer.md` the rubrics a finished run is graded by; `benchmarks/<suite>/` the paid evals that replay a fixed ticket (`python3 benchmarks/run.py 3`).
- `.claude/` is only what Claude Code needs in its own place: `skills` is a link to `skills/`, `agents/` is written from `workers/` by `bin/sync-agents` (edit the worker, run it, commit both), and `hooks/guard.py` with `settings.json` is the guard.
- `factory.toml` declares every machine setting and brake; `factory.local.toml` may set only those, or its own `x-` keys. The scripts refuse anything else, so a typo cannot leave a default in force.

- `skills/factory/` is the conductor: the stage order, the handoffs, the checkpoint pull requests, release mode and hotfix mode, and its scripts (`provision`, `branch`, `worktree` (one working copy per ticket, so unblocked tickets build at once), `gate`, `land`, `checkpoint`, `approve` (merges a checkpoint only for a product the human listed in `delegate_checkpoints`), `release`, `forward-port`, and the brakes `attempt`, `lock`, `timer`, `sast`, the static security scan, `static`, which gives a files-only product (Rigor Static) the factory's own reviewed server from `skills/factory/static/`, and `manifests`, which keeps what a product deploys inside its own namespaces). The gates are code in `scripts/gate.sh`: a run cannot pass by saying it did.
- `skills/platform/` is production: Flux on Rancher Desktop synced from the private fleet repo (`factory.toml` `fleet_repo`), a registry in the cluster, and its scripts (`bootstrap`, `onboard`, `promote`, `netprobe` (proves a NetworkPolicy from a throwaway pod), `watch`, `bot`, and `confine`). Flux applies each product as a deployer that is admin only in the product's own namespace.
- `tests/` holds the factory's own tests: `bash tests/run.sh` (it also runs `tests/contract_test.py`, which checks that `factory.yaml`, the stage files, `gate.sh`, the skills, the workers, the guard, the settings and `docs/SKILL-MAP.md` agree) and `python3 tests/guard_test.py`. Run both after changing a script or the guard; CI does, and it also validates the layout against the spec's schemas (`tests/spec_test.py`, which needs PyYAML and jsonschema).
- `skills/` also holds one skill per stage and the discipline skills they use. Most are blended from `vendor/`; `docs/SKILL-MAP.md` says what came from where.
- `vendor/` is a verbatim copy of upstream skills, and of the Open Factory Spec. Read it, never edit it. `bin/sync-upstream` restores it to the commits pinned in `vendor/VERSIONS.md`.
- Product clones live under `work_dir` (`~/repos/factory-work/<slug>/`). `<clone>/.factory/` is the product's pipeline record, committed: `idea.md`, `research.md`, `brief.md`, `spec.md`, `security-review.md`, `check.sh`, `VERIFY.md`, `evidence/`, `verify-report.md`, `RELEASE.md`, `decisions.tsv`. `<clone>/.factory/ledger` is the conductor's own note of where things stand, not committed.
- Releases follow eshop-infra's tag-based workflow: `release/<major>.x` per major series, candidates `vX.Y.Z-rc.N` in QA, `vX.Y.Z` on the commit QA passed. Every fix on a release branch is forward-ported to `main` (`forward-port.sh`); `release.sh` refuses a candidate while one is missing.
- Tickets are GitHub issues in the product's repo: one `factory:spec` parent, `factory:ticket` sub-issues with native blocked-by edges. A ticket is built on `issue/<n>-<slug>` and closed by the pull request that merges it.
- `learnings/` holds what each finished product taught the factory, as proposals for you, and `learnings/scores.tsv`, each product's grade against every rubric in `scorers/` (advisory: no gate reads them).
- Security is checked in layers, because no single green check certifies a codebase: the threat model before code (`security-review`), the reviewer and `risk.sh` on every ticket, `manifests.sh` on what every branch would deploy (the build and deploy gates and `promote.sh`: a product may create only namespaced objects in its own namespaces, and no host access), a static scan of what every branch adds (`sast.sh diff`, Semgrep CE in Docker, in the build gate), the same scan of the whole repo before research in feature mode and before release (named in the release note's Attention), and adversaries against the running product in verify.

## Rules for a factory run

A factory run is a `stage-runner` (or a seat it starts) working for the conductor. Its prompt names the product clone, the GitHub repository, the branch, the stage, and the gate.

1. **Rulings, not stalls.** Nobody answers questions mid-stage. When the idea, the spec, or the ticket leaves something open, decide it, and log the ruling with what it costs if wrong. The human's checkpoint notes outrank the idea, the idea outranks the brief, the brief the security review, the security review the spec, and the spec a ticket. A required control in the security review is never ruled away: going against one is a stop (rule 2).
2. **Four things stop you, and only these.** An irreversible or destructive operation. A security-sensitive action, including any departure from a required control in `.factory/security-review.md`. A side effect beyond your product's GitHub issues and your branch's commits (a push, a pull request, a tag, a release, a deploy, a cluster change, another repository, a message to a person). A stage so broken that every path forward is a guess. For any of them, write what you found into the decision log and the stage artifact, and hand back without passing the gate.
3. **Evidence before claims.** Say a thing works only after you ran the command that proves it in this run and read its output. A claim that something was run in this run cites its output under `.factory/evidence/`, never a temp path, which is gone when the run ends. The conductor reruns the gate anyway.
4. **Never weaken a check to pass it.** A failing test, `check.sh`, a smoke test, or a done predicate changes only when it is wrong, in its own commit that says why. For an existing check, CI, lint or test setting, and for a deleted or skipped test, the gate enforces it: that commit touches only checks and tests, and its message has a line `Check-change: <what was wrong with it>`.
5. **Stay in your clone and on your branch.** Write only under the product clone, `learnings/`, or a temp dir. Commit on the branch your prompt names and never push: the conductor lands it. On GitHub, touch only your product's issues, with `-R <repo>`; never comment on or review a pull request (that is how the human answers a checkpoint), and never handle tokens. Start no agent but the seats your skill names. A hook enforces this.
6. **Log decisions as you go** with the `decision-log` skill. One row per fork, ruling, revert, or verified unit.
7. **Fresh seats get file paths, not pasted context.**
8. **A refusal stands.** When the guard or auto mode refuses a command, do not get the same effect another way: not reworded, split up, from a script, with another tool, or through a seat. If you cannot tell which part was refused, all of it was. Fixing what the message itself asks for (`-R <repo>`, the 🤖 marker) is not a way around it. Log the command as not run, with the exact refusal, and name it under Carry. Put every refused test in the brief of each seat you start.
9. **Read `principles` before design or review work**, and read the leaf file for any principle you apply.

## Rules for the main session

- The conductor (you, following the `factory` skill) changes a product's GitHub repo, the fleet repo, or the cluster only through the scripts in `factory/scripts` and `platform/scripts`, and never merges a `factory:checkpoint` pull request: that merge is the human's approval. The one exception is `approve.sh`, for a product the human listed in `delegate_checkpoints` in `factory.local.toml`. The guard refuses a raw push, merge, release, or `kubectl apply` on a factory product.
- To add or change a skill, use the `forge-skill` skill. A stage skill has a contract with the conductor: its case in `factory/scripts/gate.sh`, its stage in `factory.yaml`, and its `stages/<stage>.md`. Change them together, and keep `docs/SKILL-MAP.md` current.
