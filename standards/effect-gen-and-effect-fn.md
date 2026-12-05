# Effect.gen inline, Effect.fn for reusable functions

**Rule.** Write inline Effect code with `Effect.gen`, and a reusable function that returns an Effect with `Effect.fn("name")` (or `Effect.fnUntraced` on a hot path), never as a function that only wraps and returns `Effect.gen`.

**Why.** `Effect.fn` names the function in stack traces and gives it a tracing span for free, and one way of writing each shape keeps the code readable to the next agent.

**Source.** Effect 4.2.0, `node_modules/effect/AGENTS.md`, "Writing `Effect` code".
