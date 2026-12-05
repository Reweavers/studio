# Fail with return yield*

**Rule.** Inside a generator, raise an error with `return yield* new SomeError(...)`, not a bare `yield*`.

**Why.** The `return` tells TypeScript the function stops there, so the code after it is not type-checked as reachable and the success type stays exact.

**Source.** Effect 4.2.0, `node_modules/effect/AGENTS.md`, "Using Effect.gen".
