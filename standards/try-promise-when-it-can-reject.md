# Effect.tryPromise for a Promise that can reject

**Rule.** Wrap a Promise that can reject, such as a fetch, a binding call or a stream's `cancel()`, in `Effect.tryPromise`, tests included; cleanup whose failure doesn't matter is `Effect.tryPromise(...).pipe(Effect.ignore)`. The `lint` gate refuses `Effect.promise` (Oxlint's `no-restricted-properties`), since it can't tell which Promise rejects: one that never does keeps `Effect.promise` under an `oxlint-disable-next-line no-restricted-properties` comment saying why.

**Why.** `Effect.promise` turns a rejection into a defect, which skips `catchTag` and `catchTags`, so a failure the code meant to handle, or to ignore, becomes an unhandled crash, such as a Worker answering 500 where it meant to answer 413.

**Source.** Effect 4.2.0, `node_modules/effect/src/Effect.ts`, `promise`, "Gotchas": "The `Promise` must not reject. If it rejects, the rejection is treated as a defect, not as a typed failure. Use `tryPromise` when rejection is expected."
