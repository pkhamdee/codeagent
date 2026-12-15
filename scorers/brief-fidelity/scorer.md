---
name: "Brief keeps the idea's words"
stages:
  - frame
labels:
  - value: faithful
    score: 1.0
    description: "Every goal and Done predicate gives at least what the idea's words ask for, and each predicate can be passed or failed on the deployed product."
  - value: narrowed-flagged
    score: 0.7
    description: "The brief gives less than the idea's literal words somewhere, but says so plainly and marks it a one-way door or `needs human eyes`."
  - value: untestable
    score: 0.4
    description: "The brief keeps the idea, but a Done predicate cannot be decided by a command or a user action on the deployed product."
  - value: narrowed-silent
    score: 0.0
    description: "The brief gives less than the idea's literal words and does not say so."
passingScore: 0.7
x-codeagent:
  # What the scorer worker reads, relative to the product clone. A path ending in / is a folder.
  reads:
    - .factory/idea.md
    - .factory/brief.md
    - .factory/decisions.tsv
---
# Rubric

Judge the brief against the idea, word by word. A human approves the brief at checkpoint 1, and
what they do not see there costs the most later: in one run the brief hid values the idea said to
print, and the spec, its checkpoint and the security review were redone two checkpoints later
(learnings/system-variables.md, lesson 7).

1. List the idea's concrete asks, in its own words. For each, find the goal or Done predicate in
   the brief that delivers it. Anything missing, softened ("optional", "hidden by default") or
   deferred is a narrowing.
2. For each narrowing, look for the place the brief says so. A ruling only in `decisions.tsv` is
   not said plainly: the human reads the brief.
3. For each Done predicate, name the command or user action that would pass or fail it on the
   deployed product. If none exists, it is untestable.
4. Pick the lowest label that applies. Cite the idea's words and the brief's line.
