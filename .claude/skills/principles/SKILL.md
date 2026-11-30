---
name: principles
description: The engineering principles every factory decision is judged by. Read before designing, slicing, building, or reviewing, and whenever a tradeoff has no obvious answer.
---

# Principles

Each line names when a principle applies. Before you apply one, read its leaf at `leaves/<name>.md` in this folder. Name the principle in the decision log row for any choice it changed.

## Core

- `laziness-protocol`. Sizing a diff, or tempted to add an abstraction or a layer. Prefer deletion and the smallest change that solves the problem.
- `foundational-thinking`. Before writing logic. Get the core types and data structures right first.
- `redesign-from-first-principles`. A new requirement lands on an existing design. Redesign as if it had been there from day one.
- `attack-the-premise`. Two fixes sharing one premise failed the same gate. Write the premise down and test it.
- `subtract-before-you-add`. Sequencing an addition or rewrite. Remove dead weight first.
- `minimize-reader-load`. Code that is hard to trace. Collapse one-caller wrappers, shrink mutable scope.
- `outcome-oriented-execution`. A planned rewrite with phases. Converge on the target, skip throwaway compatibility states.
- `experience-first`. Product or scope tradeoffs. Fewer polished features beat more rough ones.
- `exhaust-the-design-space`. A decision with no precedent. Build 2 or 3 competing prototypes and compare.
- `build-the-lever`. Any non-trivial repeated work. Build the script that does it or proves it.

## Architecture

- `model-the-domain`. Stateful logic, or the same shape assumption repeated across files. Encode it in one structure.
- `boundary-discipline`. Validation and error handling. Guard at system boundaries, trust internal types.
- `type-system-discipline`. Designing types or signatures. Make illegal states unrepresentable.
- `make-operations-idempotent`. Commands and loops that may be retried. Converge to the same end state.
- `migrate-callers-then-delete-legacy-apis`. A new internal API beside an old one. Migrate and delete in one wave.
- `separate-before-serializing-shared-state`. Concurrent writers to one file, branch, or object. Remove the sharing first.

## Verification

- `prove-it-works`. Before declaring anything done. Check the real artifact, not a proxy.
- `fix-root-causes`. Debugging. Fix the first place the system went wrong.
- `sequence-verifiable-units`. Multi-step work. Small units, each ending in a check, verified before the next.
- `test-behavior-not-implementation`. Writing or keeping a test. Assert what users of the code can observe.
- `explain-the-number`. Before trusting a measurement. Find what limits it and what else it could be measuring.

## Delegation

- `guard-the-context-window`. Large outputs or long files. Send bulk to a subagent, keep the summary.
- `never-block-on-the-human`. Tempted to ask on reversible work. Proceed and record the ruling.

## Meta

- `encode-lessons-in-structure`. The same instruction written a second time. Turn it into a check, a script, or a type.

Source: the `principle-*` skills from pstack (MIT, Lauren Tan), bodies copied unchanged into `leaves/`.
