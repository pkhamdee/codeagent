---
name: domain-model
description: Build and sharpen a product's domain language and record its hard-to-reverse decisions. Use when writing or editing GLOSSARY.md, recording an ADR, or when terms are fuzzy or used inconsistently.
---

# Domain model

Agents that share words build things that fit together. Every build run reads the glossary cold, so a fuzzy term here becomes three different implementations.

## Files

- `GLOSSARY.md` at the product root. Format in [GLOSSARY-FORMAT.md](GLOSSARY-FORMAT.md).
- `docs/adr/NNNN-<slug>.md`. Format in [ADR-FORMAT.md](ADR-FORMAT.md).

## The glossary

- **Sharpen fuzzy language.** When the idea says "account", decide whether that is the Customer or the User, and write both down if both exist.
- **One name per thing.** Pick the canonical term and list the words to avoid for it.
- **Stress it with scenarios.** Invent concrete cases at the boundary between two concepts ("a member joins after voting opened: are they a Voter?"). If the definitions cannot answer, they are not sharp enough.
- **Check it against the code.** When the code and the glossary disagree, one of them is wrong. Fix it and log which.
- **Update it the moment a term settles**, not at the end.

The glossary holds domain terms only. No file paths, no implementation detail.

## ADRs

Write an ADR only when all three hold: the decision is hard to reverse, it would surprise a future reader, and there was a real alternative. Keep each to a few sentences: the context, the decision, and what was given up. Number them in order and never rewrite an accepted one. Supersede it with a new one.

Source: mattpocock `domain-modeling`, with its format files, minus the parts that question the human.
