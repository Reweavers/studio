# Test Effect code with @effect/vitest

**Rule.** Write a test of Effect code as `it.effect` from `@effect/vitest`, and move time with `TestClock` rather than waiting.

**Why.** `it.effect` runs the Effect with the test services provided, so a test that sleeps for a minute finishes at once and the same code runs in the test as in the app.

**Source.** Effect 4.2.0, `node_modules/effect/ai-docs/src/09_testing/10_effect-tests.ts`.
