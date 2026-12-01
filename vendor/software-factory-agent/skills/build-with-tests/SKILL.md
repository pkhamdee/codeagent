---
name: build-with-tests
description: Project standard for writing code in this repo — read existing patterns first, write tests alongside code, enforce typecheck + lint + test before reporting complete.
---

# Build with Tests

Guidelines for how every builder agent in this project writes code.

This skill is loaded by `backend-builder` and `frontend-builder`. It defines the standard for how code is written here: matching existing patterns, writing tests alongside code, and running the full check suite before reporting complete.

---

## The Core Rule

Tests are not written after the code works. Tests are written alongside the code, as part of the same unit of work.

If you cannot write a test for what you just built, you either built it wrong or the spec is unclear. Stop and resolve it — do not ship untestable code.

---

## Before You Write Anything

1. **Read the existing code in the area you are about to change.** Find the pattern. Understand the naming, the structure, the imports. You are joining an existing codebase, not starting one.

2. **Find the closest existing feature.** Something similar to what you are building probably already exists. Read it entirely. Your new code should look like it came from the same person who wrote that feature.

3. **Check the CLAUDE.md rules.** Read them before writing a single line. Violations discovered after the fact are expensive.

---

## How to Match Existing Patterns

Look for:
- How files in this area are named (camelCase, kebab-case, PascalCase)
- Where imports are ordered and grouped
- Whether the project uses `async/await` or `.then()` chains
- How errors are thrown and caught
- How types are defined (inline, separate file, co-located)
- How test files are named and where they live
- What mocking patterns are used in tests

When in doubt: copy the structure of the nearest existing example and adapt it.

---

## What Tests to Write

### For backend code (services, routes, jobs)

**Unit tests for services:**
- One test file per service (e.g. `invoiceService.test.ts`)
- Test each method: happy path + at least two failure paths
- Mock external dependencies (database, email, queue) unless the project tests against real infrastructure
- Test business rule enforcement explicitly

**Integration tests for routes:**
- One test file per route group (e.g. `invoices.test.ts`)
- Test each endpoint: valid request, invalid input, missing auth, wrong tenant
- Use the real request/response cycle (supertest or equivalent)

### For frontend code (components, hooks)

**Component tests:**
- One test file per component (e.g. `InvoiceList.test.tsx`)
- Test: renders correctly with data, renders loading state, renders empty state, renders error state
- Test user interactions: button clicks, form submissions, navigation

**Hook tests:**
- Test the hook's return values across state transitions
- Test that the hook calls the right API endpoints

---

## The Check Suite

Before reporting any task complete, run all three:

```bash
npm run typecheck   # zero errors required
npm run lint        # zero errors required (warnings acceptable)
npm test            # all tests pass required
```

If any check fails:
1. Read the error carefully
2. Fix the root cause — do not suppress the error
3. Re-run the check
4. Only report complete when all three pass

---

## Common mistakes to avoid

- Adding a `// @ts-ignore` comment instead of fixing the type error
- Writing tests that only test the happy path
- Asserting implementation details instead of behaviour (e.g. "this function was called" instead of "this result was returned")
- Leaving TODO comments in production code
- Importing from a path that does not exist and expecting it to be created later
- Writing a test that passes because the assertion is missing, not because the code is correct
- Calling `any` to avoid a type error

---

## If tests are hard to write

If a piece of code is difficult to test, it is usually because:

1. **It does too many things.** Split it into smaller functions.
2. **It has hidden dependencies.** Make dependencies explicit (inject them, import them at the top, not buried inside a function).
3. **It is too tightly coupled to infrastructure.** Separate the logic from the I/O.

Refactor the code to make it testable. Do not skip the test.
