---
name: frame-idea
description: Factory stage, first. Turn a raw idea into a brief with a falsifiable definition of done, by interviewing the idea instead of the human. Use when the factory conductor starts a frame run, or when asked to frame an idea.
---

# Frame the idea

An idea is thinner than it feels. The interview the human would have had with you happens here, on paper. You ask the questions, you answer them with your best recommendation, and you mark every answer that is yours. The human reads the brief at the first checkpoint and approves it or sends it back with notes; write it so that takes five minutes.

If your prompt carries Human direction (notes from that checkpoint), they outrank the idea. Apply them, and log one row per note.

In feature mode, `.factory/research.md` maps the existing code. Read it first; its open questions are decisions for you to rule on.

Output: `<product>/.factory/brief.md`, committed.

## 1. Read before you ask

Read `.factory/idea.md` twice. Its frontmatter gives the title and the GitHub repository. If the repository already had code before this idea, read enough of it to frame the idea as a change to that product. Anything the human wrote is a decision. Never reopen it.

Then look outward. Find two or three existing things that solve a neighboring problem and note what they do well and badly. Search the web if you have the tool. Say in the brief what you looked for and what you found.

## 2. Work the design tree

List the decisions this idea forces. Each decision branches into the ones that hang off it. The frontier is every decision whose prerequisites are settled.

Cover this ground:

- What kind of thing this is, and who uses it.
- Why they want it, and what success looks like to them.
- Goals, non-goals, and anti-goals (what would make it a failure even if it works).
- What the user touches: a web page, a CLI, an API, a library, a mobile app.
- The smallest version that delivers the why.

For each frontier decision, in order:

1. If the idea answers it, record the answer as theirs.
2. If a fact settles it, go find the fact.
3. If running something settles it, use the `prototype` skill.
4. Otherwise decide it yourself. Pick the option that serves the why with the least to build (`experience-first`, `laziness-protocol` in `principles`). Record it under Assumptions with what it costs if wrong.

Stop when the frontier is empty.

## 3. Cut scope to a first release

Fewer polished features beat more rough ones. Sort every wanted behavior into the first release or Later. The first release is the smallest set that delivers the why end to end for one real user. Everything else goes under Later, by name, so nothing is silently dropped.

## 4. Write the done predicates

"Done means" is the contract the verify stage checks, item by item, on the real product. Each predicate is something a command or a user action can pass or fail.

- Good: `Running "todo add milk" then "todo list" prints a line containing "milk".`
- Bad: `Users can manage their tasks easily.`

Write 5 to 12. Cover the main path, the first-run experience from an empty state, at least one failure the user will hit (bad input, missing file, no network), and how the user gets it running.

## 5. Write the brief

```markdown
# <Title>

## Why
Who wants this and what changes for them. Two or three sentences.

## What it is
The kind of thing, what the user touches, and the one path that matters most.

## Goals
## Non-goals
## Anti-goals

## Prior art
What exists, what to keep, what to avoid. With links.

## Approaches
Two or three ways to build it, what each trades off, the one chosen, and why.

## First release
The behaviors in scope.

## Later
The behaviors deliberately left out.

## Done means
- [ ] One falsifiable predicate per line.

## Assumptions
One line each: the question, my call, what it costs if wrong. Mark one-way doors.

## Release target
What a release consists of for this product. Every release is a `release/N.x` branch, a `vX.Y.Z` tag, and a GitHub Release in the product's repository; say what else the artifact is (a package, a binary, a container image, a static build) and what is left for the human, such as a deploy
(a tagged repo that installs and runs from the README, a built binary, a container image).

## Rigor
Static, Low, Medium, or High as the first word, then why. Money, personal data, accounts, writes, or anything hard to undo raise it. The factory sizes everything after by this word (the gate prints `RIGOR <level>`): at Low, three tickets at most, one review fix round, one adversary pass, two attempts per stage. Do not pick High to be safe: it buys ceremony, not safety, and the security review and gates run at every level.
**Static** is for a product that is only files: HTML, CSS, images, fonts. No script, no form, no data, no server code, nothing loaded from another host. The factory then supplies the server, the manifests, the smoke test and a standing security review, the line skips the security and deploy stages, and checkpoint 2 is also checkpoint 3. Say under Release target "served by the factory's static base". One script, one form or one outside font makes it Low: the gate refuses it at Static, and the served page blocks it.
```

Approaches covers how it gets built at the level a user would care about: platform, language, where data lives. Detailed design belongs to the spec stage. When the idea names a stack, use it.

## 6. Check it, log it, commit

- Read the brief as a builder who never saw the idea. Could they start a spec without asking you anything? Fix what they would ask.
- Check that every Done predicate can fail.
- Log the scope cut, the chosen approach, and each one-way-door assumption with the `decision-log` skill.
- Commit on the run's branch: `git -C <product> add -A && git -C <product> commit -m "frame: brief"`.

## Stop the line when

The idea asks for something you must not build, or it is so open that two readers would build unrelated products and nothing in it favors one. Write the two readings into `brief.md` under a `## Blocked` heading, leave out `## Done means`, log it, and exit. The human picks.

Sources: superpowers `brainstorming` (what and why before how, goals/non-goals/anti-goals, approaches), mattpocock `grilling` (design tree and frontier, recommended answers), pstack `figure-it-out` (falsifiable done, rigor).
