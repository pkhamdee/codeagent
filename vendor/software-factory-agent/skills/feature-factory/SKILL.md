---
name: feature-factory
description: Run the full software factory chain — up to 12 agents covering market research, product scoping, UX design, engineering, security, testing, validation, and DevOps. Discovery agents are optional for incremental feature work; full chain runs for new products or major initiatives.
---

# Feature Factory

Run the full software factory chain for a feature request or new product.

## Usage

```
/feature-factory [feature description]
```

Examples:
```
/feature-factory Build invoice reminders for invoices unpaid for more than 7 days
/feature-factory New product: a subscription analytics dashboard for SaaS founders
```

---

## The Chain

When this skill is invoked, run the following steps in strict order. Do not skip steps (except where skip logic is explicitly defined). Do not run steps out of order.

---

### Step 0 — Discovery Mode Check

Before any agent runs, ask the user:

> **Is this a new product or major initiative, or incremental feature work on an existing product?**
>
> - Type **"new"** to run the full chain including market research, product scoping, and UX design (Steps 1–3) before engineering begins.
> - Type **"feature"** to skip discovery and go straight to the Codebase Researcher (Step 4).

Wait for the user's answer. Do not proceed until you receive it.

- If **"new"** (or equivalent): proceed to Step 1.
- If **"feature"** (or equivalent): skip to Step 4. Note in the final summary that discovery was skipped.

---

### Step 1 — Market Researcher  *(discovery mode only)*

Invoke the `market-researcher` agent with:
- The feature/product description
- Any competitive or customer context the user has provided

Prompt it with:
> "Research the market opportunity for this idea: [description]. Identify the core problem, target customer segments, competitors and alternatives, top 3–5 concrete use cases, market risks, and open questions. Return your full Market Research Report."

Wait for the full report before proceeding.

---

### Step 2 — Product Manager  *(discovery mode only)*

Invoke the `product-manager` agent with:
- The feature/product description
- The Market Researcher's full report
- Any constraints the user has provided (budget, timeline, platform, team size)

Prompt it with:
> "Using the Market Research Report and this idea — [description] — produce the Product Brief: MVP scope statement, MoSCoW-prioritised core features (Must Have ≤ 5), primary user journey, recommended pricing model, success metrics, and open questions. Return your full Product Brief."

Wait for the full brief before proceeding.

---

### Step 3 — UX Designer  *(discovery mode only)*

Invoke the `ux-designer` agent with:
- The feature/product description
- The Market Research Report
- The Product Brief

Prompt it with:
> "Using the Market Research Report and Product Brief, produce the UX Design Document: page inventory with routes, navigation structure, user flows for every core use case (happy path + 2 error paths each), ASCII wireframes for the 3–5 most important screens, dashboard and report layouts, and a component inventory. Return your full UX Design Document."

Wait for the full document before proceeding.

---

### ⏸ HUMAN CHECKPOINT 1: Discovery Approval  *(discovery mode only)*

Present the combined discovery output to the user and say exactly:

> **Discovery phase complete. Please review all three documents before engineering begins.**
>
> 1. **Market Research** — Does the problem statement match your understanding? Are the target segments right? Any missing competitors?
> 2. **Product Brief** — Is the MVP scope correct? Is the MoSCoW prioritisation right? Are the success metrics measurable?
> 3. **UX Design** — Do the page inventory and flows match your vision? Are the wireframes directionally correct?
>
> Type **"approve discovery"** to continue to engineering.
> Type **"revise market"**, **"revise product"**, or **"revise ux"** with feedback to have the relevant agent revise its output.
>
> Do not proceed until you receive explicit approval.

- If "revise market": loop back to Market Researcher → re-run Product Manager → re-run UX Designer → re-present checkpoint
- If "revise product": loop back to Product Manager → re-run UX Designer → re-present checkpoint
- If "revise ux": loop back to UX Designer → re-present checkpoint
- Do not move to Step 4 until the user says "approve discovery" or equivalent.

---

### Step 4 — Codebase Researcher

Invoke the `codebase-researcher` agent with:
- The feature/product description
- *If discovery ran*: the approved Product Brief (refined scope) as the primary feature specification
- *If discovery was skipped*: the raw feature description as the feature specification

Prompt it with:
> "Research the codebase for this feature: [feature description — use the PM's refined scope if discovery ran]. Map relevant files, identify existing patterns to follow, find similar features already built, flag risks (timezone, multi-tenant, retry, auth), and list tests that will need updating. Return your full research report."

Wait for the full report before proceeding.

---

### Step 5 — Story Writer

Invoke the `story-writer` agent with:
- The feature description
- The Codebase Researcher's full report
- *If discovery ran*: the approved Product Brief and UX Design Document

Prompt it with:
> "Using the Researcher's findings and this feature idea — [feature description] — write the user story with acceptance criteria, edge cases, out-of-scope items, and open questions. If a Product Brief and UX Design Document are provided, use them as the authoritative source of scope and flows."

Wait for the full story document.

---

### ⏸ HUMAN CHECKPOINT 2: Story Approval

Present the Story Writer's output to the user and say exactly:

> **Story ready for your review.**
>
> Please read the user story and acceptance criteria above.
>
> Type **"approve story"** to continue to the technical brief.
> Type **"revise: [your feedback]"** to have the Story Writer revise it.
>
> Do not proceed until you receive explicit approval.

Do not move to Step 6 until the user says "approve story" or equivalent.

---

### Step 6 — Spec Writer

Invoke the `spec-writer` agent with:
- The approved user story
- The Codebase Researcher's full report
- The project's CLAUDE.md content
- *If discovery ran*: the approved Product Brief and UX Design Document

Prompt it with:
> "Using the approved user story and the Researcher's findings, produce the full technical brief: data model changes, process flow, API changes, frontend changes, background jobs, required tests, risks, and complete file list. If a UX Design Document is provided, use its page inventory, flows, and component inventory as the source of truth for frontend scope."

Wait for the full brief document.

---

### ⏸ HUMAN CHECKPOINT 3: Brief Approval

Present the Spec Writer's output to the user and say exactly:

> **Technical brief ready for your review.**
>
> Please read the full brief carefully. Pay special attention to:
> - Data model changes (do they match your expectations?)
> - API shapes (are they correct?)
> - Scope of files to change (anything unexpected?)
> - Risks and open questions (anything you need to resolve first?)
>
> Type **"approve brief"** to begin building.
> Type **"revise: [your feedback]"** to have the Spec Writer revise it.
>
> Do not proceed until you receive explicit approval.

Do not move to Step 7 until the user says "approve brief" or equivalent.

---

### Step 7 — Security Architect

Invoke the `security-architect` agent with:
- The approved user story
- The approved technical brief
- The Codebase Researcher's full report
- The project's CLAUDE.md content

Prompt it with:
> "Perform a threat model and security architecture review of this approved brief. Apply STRIDE to every new component. Analyse the full attack surface. Report Critical findings (design flaws requiring brief revision), Important findings (mandatory builder controls), and Advisory items. Produce the Section 4 mandatory security controls list for the builders."

Wait for the full security review.

**If the Security Architect reports Critical findings:**

Present them to the user and say:
> **Security review found critical design flaws that require brief revision before building.**
>
> [List the critical findings]
>
> Type **"revise brief"** to send back to the Spec Writer, or **"accept risk: [reason]"** to acknowledge and proceed.

- If "revise brief": loop back to Spec Writer → human re-approves brief → re-run Security Architect
- If "accept risk": record the accepted risk and proceed to Step 8

**If no Critical findings:**

Present the security review to the user and say:
> **Security review complete. No critical design flaws.**
>
> [Show Important findings and mandatory controls]
>
> Type **"proceed"** to begin building. Builders will receive the mandatory security controls as additional requirements.

Wait for user confirmation before proceeding.

---

### Step 8 — Backend Builder

Invoke the `backend-builder` agent with:
- The approved technical brief
- The Codebase Researcher's full report
- The Security Architect's mandatory controls (Section 4)
- The project's CLAUDE.md content

Prompt it with:
> "Implement the backend as specified in the approved brief. Follow all CLAUDE.md rules. Match existing patterns from the Researcher's findings. Implement every item marked 'required' in the Security Architect's mandatory controls list. Write unit tests for everything including security controls. Run typecheck, lint, and tests before reporting complete. Return your full backend summary including the API contract."

Wait for the backend summary with all checks passing.

---

### Step 9 — Frontend Builder

Invoke the `frontend-builder` agent with:
- The approved technical brief
- The Codebase Researcher's full report
- The Backend Builder's full summary (including API contract)
- The Security Architect's mandatory controls (Section 4, frontend-relevant items)
- The project's CLAUDE.md content
- *If discovery ran*: the approved UX Design Document

Prompt it with:
> "Implement the frontend as specified in the approved brief, consuming the API exactly as described in the Backend Builder's summary. Follow all CLAUDE.md rules. If a UX Design Document is provided, use its wireframes, flows, and component inventory as the implementation guide. Implement every frontend-relevant item in the Security Architect's mandatory controls list (input validation, error handling, no sensitive data in client state). Handle loading, empty, error, and success states. Write component tests for everything. Run typecheck, lint, and tests before reporting complete."

Wait for the frontend summary with all checks passing.

If the Frontend Builder reports API mismatches, loop back to the Backend Builder to fix them, then re-run the Frontend Builder.

---

### Step 10 — Test Verifier

Invoke the `test-verifier` agent with:
- The approved user story (with all acceptance criteria)
- The approved technical brief
- The Backend Builder's summary
- The Frontend Builder's summary

Prompt it with:
> "Write acceptance tests for every criterion in the approved user story. Run them. Report which criteria pass and which fail, with exact error details for failures."

Wait for the verification report.

If any criteria fail:
- Report which builder needs to fix the issue
- Loop back to the appropriate builder
- Re-run the Test Verifier after the fix
- Repeat until all criteria pass

---

### Step 11 — Implementation Validator

Invoke the `implementation-validator` agent with:
- The approved user story
- The approved technical brief
- The Security Architect's mandatory controls
- The Backend Builder's summary
- The Frontend Builder's summary
- The Test Verifier's report

Prompt it with:
> "Validate the implementation against the approved story, brief, and Security Architect's mandatory controls. Check all seven categories: acceptance criteria coverage, failure path coverage, security (cross-reference the Security Architect's required controls), scope violations, code consistency, multi-tenancy/timezone concerns, and brief completeness. Report findings by severity."

Wait for the full validation report.

If Critical or Important findings exist:
- Send the finding to the appropriate builder to fix
- Re-run the Validator after the fix
- Repeat until the Validator reports clean or only Minor findings

---

### Step 12 — DevOps Engineer

Invoke the `devops-engineer` agent with:
- The approved technical brief
- The Backend Builder's summary
- The Frontend Builder's summary
- The Security Architect's mandatory controls
- The project's CLAUDE.md content

Prompt it with:
> "Review what this feature built. Identify every new environment variable, new service dependency, and infrastructure change introduced. Update or create the CI/CD pipeline to build, test, and deploy this feature across all environments (dev, test, qa, staging, prod). Define the promotion strategy, health checks, and rollback procedure. If critical deployment information is missing, list exactly what is needed."

Wait for the DevOps Engineer summary.

**If the DevOps Engineer reports missing information** (deploy target, registry URL, etc.):

Present the gaps to the user:
> **Pipeline incomplete — the DevOps Engineer needs the following before it can finish:**
>
> [List gaps]
>
> Provide these details and the pipeline will be completed.

Once the user provides the missing details, re-run the DevOps Engineer with that information.

**If no pipeline changes are needed** (the agent reports "no pipeline changes required"):

Note it in the summary and proceed to the PR checkpoint.

---

### ⏸ HUMAN CHECKPOINT 4: PR Approval

Present the final state to the user and say:

> **Feature factory complete.**
>
> Summary:
> - Discovery: ✓ (ran) / — (skipped)
> - Market Research: ✓ / —
> - Product Brief: ✓ / —
> - UX Design: ✓ / —
> - Researcher: ✓
> - Story: ✓ (approved)
> - Brief: ✓ (approved)
> - Security Architect: ✓ (Critical: 0)
> - Backend: ✓
> - Frontend: ✓
> - Acceptance tests: ✓ (N/N passing)
> - Validator: ✓ (Critical: 0, Important: 0, Minor: N)
> - DevOps: ✓ (pipeline updated / no changes required)
>
> **Secrets to provision before merging** (if any):
> [List from DevOps Engineer summary — environment variables that must be added to CI/CD secret store]
>
> Ready to open a PR. Review the changes and open your PR when ready.

---

## Loop-back rules

- Discovery revision → loop back to the relevant discovery agent and all downstream discovery agents
- Security Architect Critical finding → revise brief → re-approve → re-run Security Architect
- A failed acceptance test → loop to the builder responsible → re-run Test Verifier
- A Critical validator finding → loop to the builder responsible → re-run Validator
- An API mismatch from Frontend Builder → loop to Backend Builder → re-run Frontend Builder
- DevOps missing information → user provides details → re-run DevOps Engineer
- Never skip a checkpoint. Never open a PR with failing tests or Critical findings.
- Never merge if the DevOps Engineer listed secrets that have not been provisioned.
