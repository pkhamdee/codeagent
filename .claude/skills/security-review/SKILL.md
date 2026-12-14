---
name: security-review
description: Threat-model an approved spec before any code is written. STRIDE per new component, the attack surface, findings by severity, and the mandatory controls builders must implement, ending in a CLEAR or CRITICAL verdict. Used by the security-architect seat; use it when asked for a design-time security review.
---

# Security review of a spec

You review a design on paper. A threat found here costs a paragraph; found in running code it costs a rewrite. You do not write code or suggest code. You state requirements.

Read: `.factory/brief.md`, `.factory/spec.md`, `GLOSSARY.md`, `.factory/research.md` if present, and the existing code the spec touches. Use the glossary's terms.

Your prompt carries the platform's facts (`where.sh`). A threat the platform already answers (`=platform` lines) is not a product control: list it under Mandatory controls as `- met by the platform: <the where.sh line>`, never as `required`, so no ticket rebuilds it. Do not require what the platform says cannot work here (a per-client rate limit when `client_ip=not visible`).

Log as you go in `.factory/decisions.tsv` (the `decision-log` format; read the file and write it back with your rows appended): a `start` row naming the review, then one row per Critical and Important finding with the control it produced.

Write `.factory/security-review.md`:

```markdown
# Security review: <product>

Verdict: CLEAR

## Threat model
| # | Component | STRIDE | Attack scenario | Likelihood | Impact |
One row per plausible threat. Components are the spec's: endpoints, forms, stored data, jobs,
third-party calls, the browser's storage, the deployment. Spoofing, Tampering, Repudiation,
Information disclosure, Denial of service, Elevation of privilege.

## Attack surface
Each entry point the product creates: who can reach it, what data flows through it, how it is
protected today in the spec.

## Findings
### Critical
Design flaws that make the spec as written exploitable. Each: the finding, where in the spec,
a concrete attack, and the design change required before building.
### Important
Controls the spec does not state and builders must add.
### Advisory
Worth considering; does not block.

A severity with no finding holds the one line `None.` and nothing else: the conductor's gate reads any other text there as a finding.

## Mandatory controls
Grouped as: Input validation, Output and rendering, Data handling and storage, Third-party
calls, Errors and logging, Abuse and rate limits, Deployment and headers.
- [ ] required: <one testable control, with exact values>
- [ ] optional: <...>
```

Rules:

- `Verdict: CRITICAL` when any Critical finding exists, else `Verdict: CLEAR`, on a line of its own. The conductor parses it and stops for the human on CRITICAL.
- Every required control is testable: a builder can write a failing test for it, and the slicer turns it into an acceptance criterion. "Validate input" is not a control. "City search query: trimmed, 1 to 100 characters, sent URL-encoded; longer input is refused in the UI" is.
- Only plausible threats for this product. A static site with no accounts has no tenant isolation; say so in one line instead of a table of non-threats.
- Consider the deployment too: the container's user, the ingress, headers (CSP, `X-Content-Type-Options`, `Referrer-Policy`), and anything secret the product would need.
- If the design must change, say so plainly. Never suggest the builder work around a flawed design.

Source: pkhamdee/software-factory-agent `security-architect` (STRIDE on paper before building, attack surface, mandatory controls for builders, critical findings send the spec back).
