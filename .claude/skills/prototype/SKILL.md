---
name: prototype
description: Build a throwaway prototype to answer one design question by running something. Use when a fork in the design could be settled by trying it instead of guessing, or to check whether a state model or a UI direction is right.
---

# Prototype

A prototype is throwaway code that answers a question. Write the question down first. The question decides the shape.

- **Does this logic or state model hold up?** See [LOGIC.md](LOGIC.md). Push the state machine through the cases that are hard to reason about on paper.
- **What should this look like?** See [UI.md](UI.md). Several clearly different variations of one screen, switchable side by side.
- **Will this library, API, or approach do what we need?** Write the smallest script that calls the real thing and prints what comes back.

## Rules

1. **Throwaway from day one.** Put it under `<product>/.factory/prototypes/<question-slug>/`. Nothing in the product imports from there.
2. **Trivial to run.** One command or one file to open.
3. **No persistence unless persistence is the question.** State lives in memory.
4. **Skip the polish.** No tests, no error handling beyond what makes it run, no abstractions.
5. **Surface the state.** After every action, print or render the full relevant state.
6. **Capture the answer.** Write the question, what you ran, what you saw, and the verdict into a `README.md` beside the prototype, and log the verdict with `decision-log`. Fold the validated decision into the spec. The prototype's code never becomes the product: keeping it is a new piece of work that goes through a ticket.

Source: mattpocock `prototype` with its `LOGIC.md` and `UI.md`; the rule that a spike never becomes the product is from superpowers `brainstorming`.
