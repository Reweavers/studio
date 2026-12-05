# Errors are tagged Schema classes

**Rule.** Define each error as a `Schema.TaggedError` class, and handle errors by tag with `Effect.catchTag` or `Effect.catchTags`.

**Why.** A tagged error is typed in the error channel, so the compiler shows which failures a caller still has to handle, and catching by tag cannot swallow an unrelated failure the way a blanket catch can.

**Source.** Effect 4.2.0, `node_modules/effect/AGENTS.md`, "Error handling basics".
