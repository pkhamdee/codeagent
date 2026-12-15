---
name: verify-product
description: Factory stage after the product is live on dev. Prove the finished product against the brief's done predicates by driving it like a user, then let adversaries try to break it, and file a GitHub issue for every proven failure. Use when the factory conductor starts a verify run, or when asked whether a product is really done.
---

# Verify the product

Every ticket passed its own gate. That proves the pieces. This stage proves the whole, on the real artifact, against what the human asked for. You did not build this product, so trust nothing you did not run in this session.

Output: `.factory/verify-report.md` and evidence under `.factory/evidence/verify/`, committed on the run's branch, and one ticket issue per failure. When the verdict is VERIFIED, also `.factory/evidence/verify/walkthrough.md` and its recording (section 6). The conductor lands the branch through a pull request.

## A later cycle verifies what changed

When your prompt says this is cycle 2 or later, the earlier report on `main` holds the full proof. Do not redo it. Rerun the repro of every predicate and finding that failed last time, which the fix tickets name, then one smoke pass of every predicate on dev, and the walkthrough if the verdict will be VERIFIED. Adversaries attack only the code the fix tickets changed (`git diff <last verify commit>..main`). Say in the report which cycle's proof each predicate rests on.

## 1. Start from an empty machine

Clone the product from GitHub into a temp dir and work from the clone: `gh repo clone <repo> /tmp/verify-<slug>`. That is `main` as merged, the code a user gets. A product that only works in the directory where it was built is not done. Follow the README, and only the README, to install and start it. Every step the README leaves out is a finding.

Run `bash .factory/check.sh` in the clone.

The conductor has also deployed `main` to dev: `bash skills/platform/scripts/where.sh <slug>` (from the factory root) prints its address as `url_dev`. Check every predicate about a deployed product there, and one main user path. Use dev only as a user would: it may be public. Anything meant to break the product runs on a local copy.

## 2. Check each done predicate

For each `- [ ]` under Done means in `.factory/brief.md`:

1. Drive the product through the real user surface, per `.factory/VERIFY.md`. Use the real path a user takes, never an internal function or a test-only entry point.
2. Capture the action and the resulting state under `.factory/evidence/verify/`. Check side effects too: the file written, the row inserted.
3. Give a verdict:
   - `VERIFIED`. You ran it and saw the predicate hold.
   - `NOT VERIFIED`. You ran it and it failed.
   - `INCONCLUSIVE`. You could not run it. Say what stopped you. Inconclusive is not a pass.

When something passes too easily, suspect the way you observed it before you trust the product.

## 3. Walk the user stories

Walk the spec's user stories the same way, in batches. Pay most attention to first run from an empty state, bad input, and the failure paths. Check each line of the spec's Review focus, and each required control in `.factory/security-review.md`: try the bad input, read the response headers. At the brief's Rigor **Static** the controls belong to the factory's static base: `deploy/smoke.sh` against dev and the carried `NETPOL` line are their proof, so cite those, start one adversary on the page itself, and send a fault in the base to the conductor under Blocks instead of filing a ticket for it.

**A product with a web UI** also gets these checks, on one page of every kind it serves, each error page included. Tests and user stories pass without them. Use a headless browser you install in a temp dir, never the human's own browser, which is logged in to things.

- **Errors.** No console errors and no failed requests, apart from an error page's own status.
- **Width.** At 320, 375 and 1440 px the page itself does not scroll sideways. Look at the 375 px screenshot: when what the reader came for is off to the side, say so under Notes.
- **Keyboard.** Tab reaches everything a mouse can use, boxes that scroll included, and the keys work there. Check Chromium and WebKit: Chromium makes scrolling boxes reachable by itself, Safari does not. WebKit's Tab skips links by default: use Option+Tab for those.
- **axe-core.** Confirm each WCAG A or AA violation by using the page. A clean run does not prove the page accessible.

Run the same checks on a page you broke on purpose, so you know they can fail. Something a user cannot read or do is a ticket. The rest goes under Notes for the human.

**The NetworkPolicy proof is the conductor's.** Proving it needs a pod in the cluster, and you create none. The conductor ran `platform/scripts/netprobe.sh` after the promotion: copy `.factory/out/netpol-probe-dev.txt` to `.factory/evidence/verify/` and cite it for that control. `HOLDS` proves it; `FAILS` is a finding; `UNPROVEN`, or no file, goes in the report's Notes as a limit with its reason, and is not a finding against the product. Do not write a probe script for the human to run.

## 4. Interrogate

Use the `interrogate` skill. Adversaries attack the product, and only findings proven by a run survive. Give them the brief's intent and the clone path, and have one of them build and run the image from `docs/deployment.md`.

## 5. File tickets

For each `NOT VERIFIED` predicate, failed story, and surviving finding, create a ticket issue in the format of the `slice-tickets` skill, its body written to `<clone>/.factory/out/issue-<slug>.md` as that skill says (never a fixed `/tmp` name: hello-world #22 to #24 went out with another product's stale ticket text): labels `factory:ticket`, `factory:verify`, and `ready-for-agent`, `--parent` the spec issue (`gh issue list -R <repo> --label factory:spec`), and `--blocked-by` only another open ticket it truly needs. Before creating one, list the open tickets (`gh issue list -R <repo> --label factory:ticket`) so a rerun never files a duplicate. In What to build, give the exact command that shows the failure, what it printed, and what the brief or spec requires. Merge failures that share a root cause into one ticket.

For each `INCONCLUSIVE`, file a ticket that makes it verifiable (a missing fixture, a harness gap).

Polish that the brief does not require is not a ticket. Write it under Notes for the human.

A surviving finding that does not break the brief's intent may be ruled instead of ticketed, never just noted. A ruling that says the platform absorbs it ("Traefik stops this") is a claim: run the same attack against dev and cite that run, or ticket it. Then log the ruling (`Ruling: <why it ships as is>. If wrong: <cost>`) and put `Ruled: row <r>` under its heading. The ship stage must name every ruled row in the release note's Attention, so the human sees it before production. A proof must be replayable: commit the script or input under `.factory/evidence/verify/` and cite that path, never `/tmp`. The gate refuses a finding with neither line, and a temp path.

## 6. Record the walkthrough

Only when the verdict will be VERIFIED. At checkpoint 4 the human decides whether this goes to production, and a recording of it working is quicker to trust than a report. Walk each done predicate once more on dev, as a user, while recording. A predicate about a local-only behavior is walked on your clone; say so in its section.

- **A product with a web UI:** a video. In your temp dir, install Playwright and Chromium (`npm i playwright && npx playwright install chromium`). Use one browser context for the whole walk, `newContext({ recordVideo: { dir, size: { width: 1280, height: 720 } } })`, with `slowMo` of about 300 ms so a person can follow it. Pause a second on each result. Close the context to write the file, then copy it to `.factory/evidence/verify/walkthrough.webm`. Record the predicates only: the gate refuses a file over 25 MB.
- **A product without one** (a command, a service, a library): no video. Write `Recording: none (<why>)`, and put each command and what it printed in a fenced block in its section.
- **Never record a secret.** The recording is committed, and dev may hold real data. Where a predicate would show one, use a test value or cover it, and say so in the section.

`.factory/evidence/verify/walkthrough.md`, written fresh in this run:

```markdown
# Walkthrough: <product> at <sha>

Recording: walkthrough.webm
Where: <url_dev>

### 1. <the done predicate, word for word>
Did: <what you did, as a user would>
Saw: ![<what it shows>](<a screenshot beside this file>) or a fenced transcript
Result: VERIFIED
```

One `### ` section per done predicate, in the brief's order. The gate counts them, and checks that the recording is committed. GitHub shows this file with its screenshots inline, so the human can read it without starting anything.

## 7. Write the report

```markdown
# Verification report

Verdict: VERIFIED
Commit: <sha verified>

## Done predicates
| # | Predicate | Verdict | Evidence |

## User stories
Counts, and a row for every story not verified.

## Interrogation
One `### <finding>` per finding that survived, with the command and output, and one of:
`Ticket: #<n>` (the issue you filed) or `Ruled: row <r>` (its ruling in decisions.tsv, row 1 being the first after the header).
Then the count of dropped findings and why.

## Tickets filed
## Notes for the human
```

The `Verdict:` line is exactly one of `Verdict: VERIFIED`, `Verdict: NOT VERIFIED`, `Verdict: INCONCLUSIVE`, on a line of its own. The conductor parses it.

- `VERIFIED` only when every predicate is verified, every surviving finding is ticketed and fixed, or ruled because it does not break the brief's intent, and no `factory:ticket` issue is open.
- Otherwise the worst verdict present. The conductor sends the product back to build and runs this stage again afterward.

Never relax a predicate to reach `VERIFIED`. If a predicate is wrong or cannot be met as written, say so in the report, keep the verdict honest, and file a ticket that states the conflict.

## 7. Log and commit

Log the verdict and each issue filed with `decision-log`. Commit on the run's branch: `verify: <verdict>, N issues`. Never push. Remove the temp clone.

Sources: pstack `figure-it-out` (three verdicts, whole checked against the predicate), `create-verification-skill` (proof standards), `interrogate`, `prove-it-works`; superpowers `verification-before-completion`; affaan-m/ecc `browser-qa` (the web UI checks).
