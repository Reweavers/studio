# Effect.tryPromise for a Promise that can reject

**Rule.** Wrap a Promise that can reject, such as a fetch, a binding call or a stream's `cancel()`, in `Effect.tryPromise`, and keep `Effect.promise` for one that never rejects; cleanup whose failure doesn't matter is `Effect.tryPromise(...).pipe(Effect.ignore)`.

**Why.** `Effect.promise` turns a rejection into a defect, which skips `catchTag` and `catchTags`, so a failure the code meant to handle, or to ignore, becomes an unhandled crash, such as a Worker answering 500 where it meant to answer 413.

**Source.** Effect 4.2.0, `node_modules/effect/src/Effect.ts`, `promise`, "Gotchas": "The `Promise` must not reject. If it rejects, the rejection is treated as a defect, not as a typed failure. Use `tryPromise` when rejection is expected."
