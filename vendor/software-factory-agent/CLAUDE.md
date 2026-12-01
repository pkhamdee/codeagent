# Project: [YOUR PROJECT NAME]

## Stack

- **Language / Runtime**: <!-- TODO: e.g. TypeScript / Node.js 22 -->
- **Framework**: <!-- TODO: e.g. Next.js 15 App Router -->
- **Database**: <!-- TODO: e.g. PostgreSQL via Prisma -->
- **Queue / Jobs**: <!-- TODO: e.g. BullMQ + Redis -->
- **Email**: <!-- TODO: e.g. Resend -->
- **Auth**: <!-- TODO: e.g. Auth.js / Clerk -->
- **Testing**: <!-- TODO: e.g. Vitest + Playwright -->

## Commands

```bash
# Development
npm run dev          # TODO: adjust
npm run build        # TODO: adjust
npm test             # TODO: adjust
npm run typecheck    # TODO: adjust
npm run lint         # TODO: adjust

# Database
npx prisma migrate dev   # TODO: adjust or remove
npx prisma generate      # TODO: adjust or remove
npx prisma studio        # TODO: adjust or remove
```

## Directory Layout

```
src/
  app/          # Next.js App Router pages and layouts    (TODO: adjust)
  components/   # React components                        (TODO: adjust)
  server/       # API routes and server actions           (TODO: adjust)
  services/     # Business logic (thin API, fat service)  (TODO: adjust)
  lib/          # Shared utilities and helpers            (TODO: adjust)
  jobs/         # Background jobs / workers               (TODO: adjust)
prisma/         # Database schema and migrations          (TODO: adjust)
tests/          # Acceptance and integration tests        (TODO: adjust)
```

## Architecture Rules

- Business logic lives in **services**. API routes and server actions stay thin.
- Services call repositories or ORM directly — no raw SQL in routes.
- One service per domain (e.g. `invoiceService`, `notificationService`).
- Components fetch data through hooks or server components — no fetch() in render.
- Background jobs live in `src/jobs/`. Never run long work inside a request handler.
- All database access is scoped to the tenant — never query without a tenant filter.
- Dates and times are stored as UTC. Always convert to user timezone on display.

## Do Not Do

- Do not add cron-based scheduling — use the job queue instead.
- Do not log raw payment payloads, PII, or secrets.
- Do not expose raw database errors to clients — map to user-safe messages.
- Do not add a new npm dependency without a clear reason and a brief comment.
- Do not store tenant IDs or session data in module-level variables (not safe for concurrent requests).
- Do not skip typecheck or lint before finishing a task.

## Testing Rules

- Every service method gets a unit test.
- Every API route gets an integration test.
- Acceptance tests live in `tests/` and test features from the outside.
- Mocking policy: <!-- TODO: e.g. "mock email; use real DB via test containers" -->

## Deeper Docs

- Architecture overview: `docs/architecture.md` <!-- TODO: create if needed -->
- Billing and payment rules: `docs/billing.md` <!-- TODO: create if needed -->
- Multi-tenancy model: `docs/tenancy.md` <!-- TODO: create if needed -->
- API conventions: `docs/api.md` <!-- TODO: create if needed -->

## Coding Behavior (Karpathy Guidelines)

These apply to every task in this project, always.

**Think before coding.** State assumptions explicitly. If multiple interpretations exist, present them — don't pick silently. If something is unclear, stop and ask before writing code.

**Simplicity first.** Write the minimum code that solves the problem. No speculative features, no abstractions for single-use code, no "configurability" that wasn't requested. If you wrote 200 lines and it could be 50, rewrite it.

**Surgical changes.** Touch only what the task requires. Don't "improve" adjacent code, comments, or formatting. Match existing style. If you notice unrelated dead code, mention it — don't delete it. Remove only imports/variables/functions that *your* changes made unused.

**Goal-driven execution.** Before multi-step tasks, state a brief plan with verifiable checkpoints:
```
1. [Step] → verify: [check]
2. [Step] → verify: [check]
```
Transform vague goals into concrete ones: "fix the bug" → "write a test that reproduces it, then make it pass."

## Agent Factory Reminders

The factory has two modes. At startup it asks: **"New product or major initiative?"**

- Answer **`new`** → runs all 12 agents including the discovery phase
- Answer **`feature`** → skips discovery, starts at Step 4 (Codebase Researcher)

### Full chain order

**Discovery phase** *(new product / major initiative only)*

1. **Market Researcher** → problem, segments, competitors, use cases, risks
2. **Product Manager** → MVP scope (MoSCoW ≤ 5 Must Haves), user journey, pricing, metrics
3. **UX Designer** → page inventory, flows, ASCII wireframes, dashboard/report layouts
   ← **human approves all three together (Checkpoint 1)**

**Engineering phase** *(always runs)*

4. **Codebase Researcher** → maps files, patterns, risks (uses PM scope if discovery ran)
5. **Story Writer** → user story + acceptance criteria ← **human approves (Checkpoint 2)**
6. **Spec Writer** → technical brief: data model, API, frontend, file list ← **human approves (Checkpoint 3)**
7. **Security Architect** → STRIDE threat model + mandatory controls ← **human approves if Critical findings**
8. **Backend Builder** → API routes, services, migrations, unit tests
9. **Frontend Builder** → components, pages, hooks, UI tests (uses UX Design Document if discovery ran)
10. **Test Verifier** → acceptance tests, pass/fail per criterion
11. **Implementation Validator** → compares code against story, brief, security controls
12. **DevOps Engineer** → CI/CD pipelines, env vars, rollback ← **human approves PR (Checkpoint 4)**

### Loop-back rules

- Discovery revision → target agent reruns + all downstream discovery agents rerun
- Security Critical → revise brief → re-approve → re-run Security Architect
- Test fail → fix responsible builder → re-run Test Verifier
- Validator Critical → fix responsible builder → re-run Validator
- Never open a PR with failing tests or unresolved Critical findings

Invoke with: `/feature-factory`
