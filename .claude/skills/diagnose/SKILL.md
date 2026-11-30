---
name: diagnose
description: Diagnosis loop for bugs, failing tests, failed gates, and anything that behaves unexpectedly. Use before proposing any fix, and always on a retry after a failed attempt.
---

# Diagnose

No fix without a root cause, and no root cause without a signal that goes red on this bug. Guessing at fixes feels fast and is the slowest path there is.

## Phase 1: build a feedback loop

This is the skill. With a tight pass/fail signal that goes red on this bug, you will find the cause. Without one, staring at code will not save you. Spend most of your effort here.

Ways to build one, roughly in this order:

1. A failing test at whatever seam reaches the bug.
2. A curl or HTTP script against the running product.
3. A CLI call with a fixture input, diffed against known-good output.
4. A headless browser script that drives the UI and asserts on the DOM, console, or network.
5. A replay of a captured request, payload, or event log.
6. A throwaway harness that runs just the suspect code path.
7. A property or fuzz loop, for "sometimes wrong".
8. A bisection harness for `git bisect run`, when it worked at an earlier commit.
9. A differential loop: the same input through two versions or two configs.

Then tighten it: faster, sharper (assert the exact symptom, not "did not crash"), more deterministic (pin time, seed randomness, isolate the filesystem). For a flaky bug, raise the reproduction rate until it is debuggable: loop it, add load, narrow the timing.

Phase 1 is done when you can name one command, already run once, that is red on this bug, deterministic, and takes seconds. If you catch yourself reading code to build a theory before that command exists, stop.

For a failed gate, the loop is the gate itself: the reason is in your prompt. Run that exact check first and see the failure with your own eyes.

## Phase 2: reproduce and minimise

Confirm the loop shows the failure that was reported, not a neighbor. Then cut inputs, callers, config, and steps one at a time, rerunning after each cut, until every remaining element is load-bearing.

## Phase 3: hypothesise

Read the error message completely first. Check what changed recently: `git log`, `git diff`, new dependencies. Find a working example of the same thing nearby and list every difference.

Then write 3 to 5 ranked hypotheses before testing any. Each must be falsifiable: "If X is the cause, changing Y makes the bug disappear." A hypothesis with no prediction is a vibe.

## Phase 4: instrument

One probe per prediction. Change one variable at a time. Prefer a debugger or a targeted log at the boundary that separates two hypotheses. Tag every debug line with a unique prefix such as `[DEBUG-a4f2]` so cleanup is one grep. For a multi-layer system, log what enters and leaves each layer once, to find the layer that breaks, before going deeper. See [root-cause-tracing.md](root-cause-tracing.md) for tracing a bad value back to its origin.

For a performance problem, measure a baseline first and bisect. Logs are usually the wrong tool.

## Phase 5: fix at the root, with a regression test

Trace the symptom back to the first place the system went wrong and fix it there. A guard is a fix only when the state it handles is legitimate.

1. Turn the minimised repro into a failing test at a seam that exercises the real bug pattern.
2. Watch it fail. Apply one fix. Watch it pass.
3. Rerun the Phase 1 loop against the original scenario.

If no seam can hold the regression test, that is a finding about the design. Log it.

## When fixes keep failing

Two fixes that share a premise have failed: stop fixing. Write the premise down ("the cache is stale", "the test environment matches production") and test the premise directly. Three failed fixes means the problem is the design or your model of it, not the next patch. Return to Phase 1 with what you learned, or log that the approach is wrong and say what should change.

## Phase 6: clean up

- The original repro no longer reproduces.
- The regression test passes, or the missing seam is logged.
- Every tagged debug line is gone.
- The cause that turned out correct is in the commit message and the decision log.

Helpers: [scripts/find-polluter.sh](scripts/find-polluter.sh) finds which test leaks state into another. [condition-based-waiting.md](condition-based-waiting.md) replaces sleeps in flaky tests. [defense-in-depth.md](defense-in-depth.md) covers validating at several layers once the root is fixed.

Sources: mattpocock `diagnosing-bugs` (feedback loop first, minimise, ranked falsifiable hypotheses, tagged logs); superpowers `systematic-debugging` (read the error, compare with a working example, stop after three fixes) and its reference files; pstack `principle-attack-the-premise` and `principle-fix-root-causes`.
