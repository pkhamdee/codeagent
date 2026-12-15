---
name: research-codebase
description: Map an existing product's code before an idea changes it - the files involved, the patterns to follow, similar features already built, risks, and tests that will need updating. Read-only except for the report. Use in feature mode (an idea aimed at a repo that already has code) before framing, or when asked to research a codebase for a change.
---

# Research the codebase

An idea is about to change a product that already exists. Every later stage plans against what you report, so report what is there, with evidence, and never guess.

Read `CLAUDE.md` and `README.md` of the product, `GLOSSARY.md`, `.factory/` records of earlier ideas (brief, spec, decisions), `docs/`, the manifest files (package.json and the like), CI, and then the code the idea touches. Use Grep and Glob widely before you read deeply.

Write `.factory/research.md`:

```markdown
# Research: <idea title>

## How it works today
The parts the idea touches, how they fit, in a few paragraphs. file:line for each claim.

## Files and their roles
| File | Role | Will the idea touch it? |

## Patterns to follow
Naming, layering, error handling, test style, config. Each with one file:line example.

## Similar features already built
What can be copied or extended, with paths.

## Risks
What could break: shared state, data migrations, public interfaces, timezones, concurrency,
security boundaries, the deployment (manifests, smoke test). Each with evidence.
Then the security scan of the existing code: the conductor saves it in `.factory/out/sast-baseline.txt`
before you start. List every finding in the files the idea touches, and count the rest. Code nobody
has changed in a while is where nobody looked: a finding there is part of the risk of building on it.

## Tests that will need updating
## Open questions
What the code does not answer. The frame stage rules on each one.
```

Never edit product code. Commit the report on the branch: `research: map the code for <idea>`.

Source: pkhamdee/software-factory-agent `codebase-researcher` (map files, patterns, similar features, risks, and tests before anything is built; never guess).
