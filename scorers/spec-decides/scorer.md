---
name: "Spec decides what builders need"
stages:
  - spec
labels:
  - value: decided
    score: 1.0
    description: "No builder had to rule on a question the spec owned: interfaces, data shapes, error behavior, and where state lives were settled before the first ticket."
  - value: small-gaps
    score: 0.7
    description: "Builders ruled on a few questions the spec owned, and none of those rulings was reversed or became a verify failure."
  - value: guessed
    score: 0.0
    description: "A builder's ruling on a question the spec owned was reversed later, or a verify failure traces to it."
passingScore: 0.7
x-codeagent:
  # What the scorer worker reads, relative to the product clone. A path ending in / is a folder.
  reads:
    - .factory/spec.md
    - .factory/spec-review.md
    - .factory/decisions.tsv
    - GLOSSARY.md
---
# Rubric

A spec is good when builders can work from it without inventing design. Measure that by what the
builders actually had to decide.

1. Read the `decisions.tsv` rows written during build (stage `build`). Keep the rulings, not the
   verified units.
2. For each ruling, ask: was this a question about the product's design (an interface, a data
   shape, a failure mode, a term the glossary should define), or a detail of one ticket? Only the
   first kind is a spec gap.
3. For each spec gap, look for a later row, a `factory:verify` issue, or a reverted commit that
   undid or contradicted it. One is enough for `guessed`.
4. Read `spec-review.md`: a gap the cold reader already raised and the spec left open counts
   against the spec, not the reader.
5. Cite the decision rows by number ("row N" is the Nth data row).
