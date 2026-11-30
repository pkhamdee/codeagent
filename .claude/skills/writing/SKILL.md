---
name: writing
description: Standards for prose a human will read, such as READMEs, release notes, changelogs, briefs, specs, commit messages, and error messages. Use whenever writing or editing docs or user-facing text.
---

# Writing

Write for a reader who was not here and has no time. Lead with what changes for them.

## Structure

Decide what kind of document it is before writing, and keep the kinds apart:

- **Tutorial.** A lesson that walks a newcomer to a first success.
- **How-to.** Steps for a reader with a specific goal.
- **Reference.** Facts to look up: options, commands, formats.
- **Explanation.** Why it is the way it is.

A README quickstart is a tutorial. Every step is a command the reader can paste, followed by the output they should see. Test each step.

## Sentences

- Short, declarative, active voice. Name the actor.
- One idea per sentence. One name per thing, repeated.
- Present tense. Second person for instructions. One instruction per step.
- Give the number, the command, or the mechanism. Cut a sentence that could appear unchanged in another project's docs.
- Use the plain word: "use", not "utilize".

## Cut the tells

No praise openers, no chatbot closers, no "it is important to note". No forced groups of three. No "not just X, but Y". No decorative emoji. No dash used as a connector: use a period or a comma. No stacked hedges. No generic conclusion. The full list is in [references/unslop.md](references/unslop.md), and the layered writing standard is in [references/technical-writing.md](references/technical-writing.md).

## Error messages

Say what happened, why, and what the user can do next, in their terms. Never show a stack trace as the whole message.

## Commit messages

A subject line that says what changed, in the imperative, under 72 characters. A body only when the why is not obvious.

Sources: pstack `technical-writing` and `unslop`, copied into `references/`.
