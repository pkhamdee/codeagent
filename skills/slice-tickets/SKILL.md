---
name: slice-tickets
description: Factory stage after the security review. Break the spec into tracer-bullet tickets with blocking edges, starting with a walking skeleton that carries the check command and the verification harness. Use when the factory conductor starts a tickets run, or when asked to slice a spec into tickets.
---

# Slice the tickets

Each ticket is built by a fresh run that has never seen this session, on its own `issue/<n>-<slug>` branch, and lands on `main` through a pull request the conductor merges. The conductor builds the frontier: any open ticket whose blockers are all closed. Slice so that every merged ticket leaves a product that runs.

Output: GitHub issues in the product's repository (pass `-R <owner/repo>` to every `gh` command):

- one **spec issue**, labelled `factory:spec`, the parent of every ticket;
- one **ticket issue** per slice, labelled `factory:ticket` and `ready-for-agent`, a sub-issue of the spec issue, with GitHub's native blocked-by edges.

Slicing notes and decision-log rows are committed on the run's branch.

## 1. Read

Read `.factory/spec.md`, `.factory/brief.md`, `.factory/security-review.md`, and `GLOSSARY.md`. Use the glossary's terms in every title and description.

## 2. Ticket 01 is the walking skeleton

Verification comes before features. Ticket 01 delivers the thinnest end-to-end path through every layer, plus the machinery every later run depends on:

- The project builds and starts from an empty checkout with one documented command.
- One trivial behavior works end to end through the real user surface.
- `.factory/check.sh` exists, is executable, and exits 0 only when the build, the linter or type checker, and the whole test suite pass. Start from the factory's template, `skills/slice-tickets/templates/check.sh`: it runs the commands you name, in order, and nothing else. Keep it that short. It is not where you defend against the product's own tests misbehaving: a test that fakes a pass is a review finding against that test, and `checks_intact` stops a weakened check. It must fail on a failing test. It installs what it needs or says exactly what is missing. The conductor runs it after every ticket.
- `.github/workflows/ci.yml` runs `bash .factory/check.sh` on `pull_request` and on `push` to `main`, on `ubuntu-latest`, with a job timeout. Every later pull request must pass it before the conductor merges, so `check.sh` must work on a fresh Linux runner as well as on this machine. Pin each action by commit SHA with a `# vX.Y.Z` comment.
- No secret scan to build. The factory's own scan (`sast.sh`, with Semgrep's secrets rules) refuses a committed secret on every branch at the build gate, and over the whole repo before release. The skeleton adds `.env` and `.env.*` (except `.env.example`) to `.gitignore`, and nothing else for secrets: three products each built, hardened and argued about a hook of their own, and hello-word spent a whole ticket (#8) on one for a repo that can hold no secret.
- `.factory/VERIFY.md` exists, written with the `verify-harness` skill: how to launch the product, drive it like a user, capture evidence, and clean up.
- The ignore file, formatter, and test runner are set up per the spec's Global constraints.

## 3. Slice vertically

Size the slicing by the brief's Rigor (`## Rigor`, first word). **Low**: three tickets at most, the walking skeleton, the feature, and the release polish; the gate refuses more. **Static**: one ticket, or two at most (`static_max_tickets`): the page, `check.sh`, CI, `VERIFY.md` and the README together. The server, manifests, smoke test and security controls are the factory's static base, already on `main`: give no ticket a criterion to build, test or prove them, except that everything served is under `public/`. Medium and High: as many as the vertical slices need.


- Each ticket cuts a narrow but complete path through every layer it needs: data, logic, interface, tests. Never one layer across the product.
- A finished ticket is demoable through the user surface on its own.
- A ticket fits in one fresh context window. If you cannot hold its whole diff in your head, split it.
- Order by risk. The ticket most likely to prove the design wrong goes right after the skeleton.
- Prefactoring that makes a later ticket easy is its own ticket, placed first.
- A wide mechanical change that cannot land green in one slice runs as expand, migrate in batches, contract, each a ticket.

Give each ticket its blocking edges: only the tickets that truly gate it. Unblocked tickets build at the same time, so every edge you add makes the line wait. After the walking skeleton, most tickets need only the skeleton. A ticket is blocked by another only when it reads a file, an interface or a behavior that ticket creates. "It comes later in the story" is not a reason: the release polish documents what the skeleton and the spec already fix, so it waits for the skeleton, not for every feature. For each edge, write a line `Blocked by #<n>: <what this ticket takes from it>` in the ticket body; the gate refuses an edge without one.

## 4. Pin what the spec implies

For each line under the spec's Review focus, add an acceptance criterion to the ticket that owns that code. For each `required` control in `.factory/security-review.md`, do the same, worded as a test can check it and marked `(security)`. If the human accepted a critical risk at the security checkpoint, the decision log says so; do not build a control for it. Advisories the human asked for (`/build <ids>`, in your Carried forward) become criteria like required controls. Write "per the human" in an issue only when quoting the human's recorded words verbatim; your own ruling is yours, logged as one. Every user story and every Done predicate must be owned by some ticket's criteria. The last ticket is the release polish the brief requires: the README quickstart, first-run and empty states, and the error messages a user will see.

## 5. Publish the issues

Create the spec issue first, then the tickets **in dependency order** (blockers first), so every blocking edge can name a real issue number. Write each body to `<clone>/.factory/out/issue-<NN>.md` with a shell heredoc (`cat > <file> <<'EOF'`), which always overwrites, and pass it with `--body-file`. Never a fixed `/tmp` name: every product's runs share `/tmp`, the Write tool will not overwrite a file it has not read, and a stale body from another product then goes out under your title (hello-world #22 to #24 were filed with bangkok-weather's ticket text). Read the file back before you post it.

```bash
gh issue create -R <repo> --title "Spec: <product title>" --label factory:spec --body-file <clone>/.factory/out/issue-spec.md
# body: two lines on the product, a link to .factory/spec.md on main, and the brief's Done means list

gh issue create -R <repo> --title "<Title>" --label factory:ticket --label ready-for-agent \
  --parent <spec#> --blocked-by <n>,<n> --body-file <clone>/.factory/out/issue-NN.md
```

Leave `--blocked-by` out for a ticket with no blockers. The first ticket you create is the walking skeleton and has none. Each ticket body:

```markdown
**Stories:** 3, 4, 11

## What to build
The end-to-end behavior this ticket makes work, from the user's point of view.

Blocked by #<n>: <the file, interface or behavior this ticket takes from it>   (one line per edge; none for no blockers)

## Interfaces
- Consumes: what it uses from earlier tickets, with exact names and types.
- Produces: what later tickets rely on, with exact names and types.

## Acceptance criteria
- [ ] Each one observable through a seam the spec names, or through the user surface.

## Notes
Constraints from the spec that bind this ticket, copied with their exact values.
```

Start every issue body with `🤖 codeagent:` (the guard refuses an issue without it). Pass the body inline (`--body` with a quoted heredoc) or with `--body-file <path>`. The conductor reads the blocked-by edges, the labels, the parent, and the `- [ ]` items under `## Acceptance criteria`. Keep them exactly in this form. Name other tickets as `#<n>` in prose.

Keep file paths and code bodies out. Give interface names, types, and exact values. The builder writes the body.

If an earlier attempt of this stage already created issues, list them first (`gh issue list -R <repo> --label factory:ticket --state all`) and fix or extend them. Never create a duplicate. Close a wrong one with a comment saying which issue replaces it.

## 6. Self-check, log, commit

- Coverage: walk the spec's user stories, the brief's Done predicates, and the required security controls. Each maps to a criterion in some ticket.
- Consistency: a name produced by one ticket is spelled the same where another consumes it.
- Each criterion can fail.
- No ticket is blocked by a later ticket. Check with `gh issue list -R <repo> --label factory:ticket --json number,blockedBy`.
- Log the slicing decisions that were not obvious with `decision-log`, citing issue numbers as evidence.
- Write the number of every ticket issue you created, one per line, to `.factory/out/tickets.txt` (ignored by git). The gate checks each one, because GitHub's issue list can lag behind a just-created issue.
- Controls the security review gives a later stage (deploy manifests) belong to no ticket: list them in the spec issue's body under "Carried to the deploy stage", and name them under Carry in your hand-back.
- Commit on the run's branch: `tickets: N issues under #<spec>`. Never push.

Sources: mattpocock `to-tickets` and its GitHub issue-tracker conventions (tracer bullets, native blocking edges, sub-issues, frontier, expand and contract), as used in pkhamdee/eshop-infra; superpowers `writing-plans` (interfaces block, right-sizing, self-review); pstack `figure-it-out` (harness before features, riskiest first).
