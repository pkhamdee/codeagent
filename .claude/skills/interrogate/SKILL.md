---
name: interrogate
description: Adversarial review where fresh agents try to break a product, change, or design, and only findings proven by a run survive. Use during product verification, before a one-way-door decision, or when asked to stress-test or find blind spots.
---

# Interrogate

Adversaries try to break the thing. A finding survives only when a run proves it. Report findings. Do not fix them here.

## Frame

State the scope (a product at a path, a diff range, a design doc) and the intent: what the thing is supposed to do, in your own words, from the brief and the spec. Adversaries judge against the intent.

## Fan out

Start three `adversary` agents in one message so they run in parallel. Give each the scope, the intent, its own working copy, and one angle. Their own copies keep them from colliding: `git clone <product> /tmp/adv-<slug>-<n>`. Also give each one, word for word, every test that was refused or forbidden earlier, and say that it must not be run in any form.

Angles for a product:

1. **The hostile user.** Bad, huge, empty, and malformed input. Wrong order of operations. Interrupting it halfway. Running it twice.
2. **The new user.** A clean machine, the README only, no prior state. Missing dependencies, missing config, first-run and empty states.
3. **The spec lawyer.** Each user story and each Review focus line, read literally. Promised behavior that does not happen.

For a design or a plan, the angles are: the input it did not consider, the failure it cannot recover from, and the cheaper design that meets the same intent.

The agent definition carries the brief. In short: break it, prove each finding with a run against the real code, report the exact command, its output, and the output the intent requires. Leave out anything not run. No findings is a valid result.

If an adversary drops out, go on with the rest and say so.

## Verify

Rerun each reported command yourself, in a clean copy. Keep a finding when the output shows the failure and the failure breaks the intent. Drop the rest. Merge findings that share a root cause.

Style, naming, structure, and risks that need a future change to matter are dropped. They are not what this skill is for.

## Output

- **Intent.** The restatement.
- **Findings.** For each survivor: the command, its output, how it breaks the intent, and which adversaries found it. Say "no verified findings" when none survive.
- **Dropped.** Per adversary, the count dropped and why.

Remove the temp copies.

Source: pstack `interrogate`, with the model panel replaced by three angles on one model.
