---
name: arena
description: Run several parallel candidates at the same design or artifact, pick a base, and graft in the best parts of the others. Use for one-way-door decisions, or when a single attempt at a non-trivial artifact would lock in the wrong shape.
---

# Arena

One attempt anchors on the first idea. Several independent attempts show the design space. Use this for decisions that are expensive to reverse. For settled or mechanical work it is waste.

## A. Frame

Every candidate gets the same prompt, so the prompt is the contract.

1. State the artifact each candidate produces: a design sketch with types and module boundaries, a schema, a prototype.
2. Write the rubric: 3 to 6 concrete, gradeable criteria for success on this task. Candidates see only the task. The rubric is yours for picking.
3. Give each candidate its own output directory: `/tmp/arena-<slug>/candidate-<n>/`.

## B. Fan out

Start three subagents in one message. Each gets the task, paths to the shared grounding (brief, spec draft, glossary), its own output path, and the instruction to produce the artifact plus a short rationale naming the alternatives it considered and rejected. To push them apart, give each a different starting constraint, such as "fewest moving parts", "easiest to change later", "best first-run experience".

If one produces nothing, go on with the rest and say so.

## C. Pick a base

Read every candidate end to end. Score each against the rubric criterion by criterion, not on overall feel. Pick the base a future maintainer can extend most easily without breaking invariants. When two tie, prefer the cleaner boundary or the smaller interface.

## D. Graft

Walk each losing candidate once more for what is worth porting, usually one or two things each. Fold each in by hand so the result stays coherent under one mental model. Do not paste.

If the candidates converge on one shape, that is strong agreement. Take it. If they diverge wildly, the frame was under-specified. Reframe and rerun instead of averaging.

## E. Verify

Check the result like any other output: run what can be run. If verification finds a problem the arena missed, either the frame was wrong or a candidate caught it and you missed the graft.

## Output

One artifact, and a short note: the base and why, each graft and its source, what was rejected and why, convergence or dropouts, and the verification result. Log the pick with `decision-log`.

Source: pstack `arena`, without the cross-vendor judge.
