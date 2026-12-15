---
name: verify-harness
description: Create or update a product's VERIFY.md, the scripted way to launch the real product, drive it like a user, and capture proof. Use in the walking-skeleton ticket, and whenever a product has no scripted way to prove its behavior.
---

# Verification harness

Every product needs a scripted way to drive the real thing and prove behavior. You write it for the next agent, who reads it cold, mid-task, having never seen the product.

Output: `<product>/.factory/VERIFY.md`, plus helper scripts under `.factory/verify/`.

## 1. Interview the repo

Answer from the code and the spec:

- **Surface.** What does a user touch? A web UI, a CLI, an API, a library, a desktop or mobile app.
- **Run.** How does it start locally? Ports, env vars, seed data.
- **Drive.** How can an agent interact with it? Existing test tooling first. Otherwise: a headless browser for web, a PTY or plain subprocess for a CLI, HTTP calls for a service, a small script that imports it for a library.
- **Observe.** What evidence can be captured? Screenshots, transcripts, response bodies, logs, exit codes, files written, database rows.
- **Isolate.** Can two instances run side by side (ports, data dirs)? Each run must use its own port and data dir, because several factory runs share this machine.

## 2. Write VERIFY.md

Ground every section in what you found. Leave no placeholders.

- **Launch.** The exact command, and how to tell it is ready. Ready means usable, not that a process answers. It must work from an empty data dir, including migrations and seed data. Include teardown.
- **Doctor.** One read-only check that answers "is this instance worth driving?": process up, right build, the port is ours.
- **Drive.** The recipe with real selectors, commands, and routes from this product. Prefer stable handles (labels, data attributes, prompt strings, route paths) over coordinates.
- **Evidence.** What to capture and where it goes (`.factory/evidence/`). The proof standards: use the real user path, never internal setters or test-only endpoints. Capture the action and the resulting state. Check side effects. Mock only at a boundary to an external system.
- **Cleanup.** Stop what you started, never kill by process name. Cleanup removes instances and scratch state, never the evidence.
- **Features.** One short entry per user-facing feature: how to reach it, how to drive it, and what observable end state proves it works. See [feature-map-example/](feature-map-example/) for the shape. Later tickets add their feature here.

Any helper script is executable and its invocation is shown in the doc.

## 3. Prove it before handing over

Run your own instructions end to end once: launch, doctor, drive one feature, capture evidence, clean up. Confirm the evidence still exists after cleanup. Fix what fails. A harness that was never executed is a draft.

Source: pstack `create-verification-skill`, written as a doc inside the product instead of a generated skill.
