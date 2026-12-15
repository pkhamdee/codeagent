---
name: write-spec
description: Factory stage after the brief is approved. Turn the brief into a spec, a glossary, and the design decisions a builder cannot make alone, then have a cold reader check it. Use when the factory conductor starts a spec run, or when asked to write a spec from a brief.
---

# Write the spec

A spec is the set of decisions the builders cannot make alone. Each build run sees one ticket and this spec, with no memory of this session. What you leave vague here, six different runs will each decide differently.

Outputs, all committed in the product repo:

- `.factory/spec.md`
- `GLOSSARY.md` at the product root
- `docs/adr/NNNN-<slug>.md` for each one-way-door decision
- `.factory/spec-review.md`

The human reads the spec at the second checkpoint, and a security architect threat-models it right after. If your prompt carries Human direction (checkpoint notes, or critical security findings to design out), it outranks the brief: apply it and log one row per item.

## 1. Ground

Read `.factory/brief.md` and `.factory/idea.md`. Read `principles`. If the product repo already has code (a later cycle), read enough of it to explain how the relevant parts work today.

**When the brief's Rigor is Static**, the server is not yours to design. The conductor has already committed the factory's static base on this branch: `Dockerfile`, `deploy/`, `docs/deployment.md` and `.factory/security-review.md`. Read `deploy/nginx.conf` and that review, state "served by the factory's static base" as the one Global constraint about serving, and edit none of those files (the gate compares them with the factory's copy). The product's files live under `public/`, starting at `public/index.html`. Specify only what a visitor sees and how it is checked; skip section 3's two shapes, and write no ADR. One or two pages is a full spec here. If the brief turns out to need a script, a form, or anything from another host, stop: it is not Static, and the hand-back says so under Blocks.

## 2. Name things

Use the `domain-model` skill. Write `GLOSSARY.md`: each domain term, one definition, and the words to avoid for it. Use these terms, and only these, everywhere after. One name per thing.

## 3. Design the shape

Trace every part the product needs. Then sketch two different shapes for it: the modules, what each owns, and the interfaces between them. Pick the one where each piece of state has one owner, each task has one way to do it, and callers need to know least.

- For a one-way door (the storage model, the public interface, the framework), use the `arena` skill, or settle it by running something with the `prototype` skill. Record the outcome as an ADR per `domain-model/ADR-FORMAT.md`.
- Name the data shapes first (`foundational-thinking`). Give the core types as code when a type says it more precisely than prose.
- Choose boring, well-documented tools unless the brief gives a reason not to. Pin major versions.

## 4. Choose the seams

A seam is a public boundary where behavior is observed without reaching inside. Tests live at seams. List the seams the product will be tested at, each with a line on what it catches and what it misses. Prefer the highest seam and the fewest seams. Builders test only at these.

## 5. Write the spec

```markdown
# <Title> spec

## Problem
The problem from the user's point of view.

## Solution
The solution from the user's point of view.

## User stories
A long numbered list: "As a <actor>, I want <feature>, so that <benefit>".
Cover every First release behavior in the brief, including first run, empty states, and failures.

## UX
Only for a product with a user interface. The screens (one line each, with the route), the flow
for each user story including its error paths, a rough ASCII wireframe of the two or three
screens that matter most, and the states every screen has: empty, loading, error, success.

## Implementation decisions
Modules and what each owns. Interfaces between them, with exact names and types.
Data shapes. Storage. External services. Error handling at the boundaries.

## Global constraints
Project-wide requirements every ticket inherits, one line each, with exact values:
language and runtime versions, dependency limits, naming and copy rules, platforms.

## Testing decisions
The seams. What a good test is here. The test runner and the command.

## Verification
How a user drives the real product: the command that starts it, and the surface they touch.
Each Done predicate from the brief, mapped to how it will be proven.

## Review focus
The five inputs or failure modes the stories imply but do not spell out, most likely first.
The spec's silence on an input is not permission for that input to break the product.

## Out of scope
Everything under Later in the brief, plus what this design rules out.

## Open rulings
Each thing the brief left open that you decided here, and what it costs if wrong.
```

Keep file paths out of the spec except for the top-level layout. They go stale. Exact interface names, types, and values stay in.

## 6. Cold-reader check

Start the `cold-reader` agent. Give it only the paths to `.factory/brief.md`, `.factory/spec.md`, and `GLOSSARY.md`. It answers as a builder who must plan from the spec alone, and writes its questions and findings to `.factory/spec-review.md`.

Sort what comes back:

- **Answered already** by the brief or the idea. Put the answer in the spec.
- **Minor.** A sensible builder could settle it. Settle it in the spec and list it under Open rulings.
- **Changes what gets built.** Decide it the way the brief's Why points, put it under Open rulings marked `needs human eyes`, and log it.

Append a `## Resolution` section to `spec-review.md` with one line per numbered item, by its number, starting with what became of it:

- `<n>. Changed: <what the spec now says>`
- `<n>. Declined: <why the spec stands>`. The human sees every declined item at checkpoint 2, and the security review may raise it again.
- `<n>. Answered: <where the spec or brief already says it>`

The gate refuses an item without one. One round only.

## 7. Self-check, log, commit

- Every First release behavior in the brief has a user story. Every Done predicate has a line under Verification.
- Names and types match everywhere they appear.
- No line decides nothing ("handle edge cases", "add validation", "TBD").
- Log the chosen shape, each ADR, and each `needs human eyes` ruling with `decision-log`.
- Commit on the run's branch: `spec: design, glossary, ADRs`.

Sources: pkhamdee/software-factory-agent `ux-designer` (screens, flows, wireframes, states); mattpocock `to-spec` (template, seams), `domain-modeling` (glossary, ADRs); pstack `architect` (two shapes, one owner per state); superpowers `brainstorming` builder check and `writing-plans` (global constraints, review focus).
