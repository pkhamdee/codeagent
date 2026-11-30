---
name: tdd-loop
description: The red, green loop for building features and fixing bugs test-first, with the rules that make tests worth keeping. Use when implementing any ticket or bug fix, before writing implementation code.
---

# TDD loop

No production code without a failing test first. If you wrote code before its test, delete the code and start from the test. Keeping it "as reference" is how untested code ships.

## What a good test is

A test verifies behavior through a public interface. It reads like a specification ("user can check out with a valid cart") and it survives a refactor because it does not know the internals. See [tests.md](tests.md) for examples, [mocking.md](mocking.md) for when a mock is allowed, and [writing-good-tests.md](writing-good-tests.md) for more patterns.

## Seams: where tests go

A seam is a public boundary where you observe behavior without reaching inside. Test only at the seams the spec names under Testing decisions. If the ticket needs a seam the spec lacks, add it at the highest point you can and log the ruling. Fewer seams is better.

## The loop

1. **Red.** Write one test for one behavior. Run it. It must fail, and fail for the reason you expect (the behavior is missing), not a typo or an import error. A test that passes on first run proves nothing: you are testing something that already exists, or testing nothing.
2. **Green.** Write the least code that passes. No extra options, no handling for cases no test asks for. Run the test and the tests around it.
3. **Commit.** Then pick the next behavior.

One slice at a time: one test, one implementation, repeat. Each test responds to what the last cycle taught you.

Restructuring is a separate step. Do it when green, in its own commit, with the tests unchanged and still passing.

## Anti-patterns

- **Implementation-coupled.** Mocks internal collaborators, tests private methods, or checks through a side channel. The tell: it breaks on a refactor that changed no behavior.
- **Tautological.** The assertion recomputes the expected value the way the code does. Expected values come from an independent source: a literal, a worked example, the spec.
- **Horizontal slicing.** All the tests first, then all the code. Bulk tests verify imagined behavior.
- **Testing the mock.** The assertion is about what the mock was called with, and no real behavior ran.
- **Weakened to pass.** An assertion loosened, a case skipped, or an expected value edited to match the output. The test was right or it was wrong. Decide which, and say so in the commit.

## For a bug

Write the test that reproduces the bug before the fix. Watch it fail. Fix. Watch it pass. Then prove the test guards the fix: revert the fix, see red, restore it, see green.

## Excuses and what is true

| Excuse | Reality |
| --- | --- |
| "Too simple to test" | Simple code breaks. The test takes thirty seconds. |
| "I'll add tests after" | A test written after passes immediately and proves nothing. |
| "I already tried it by hand" | A manual check is gone the moment you close the terminal. |
| "Deleting this working code is wasteful" | Unverified code is a debt, and keeping it biases the test you write next. |
| "The test is hard to write" | Hard to test means hard to use. Listen to it and fix the interface. |

Sources: mattpocock `tdd` (seams, anti-patterns, vertical slices) with its `tests.md` and `mocking.md`; superpowers `test-driven-development` (the iron law, watch it fail, excuses table); pstack `principle-test-behavior-not-implementation`.
