# Services for behaviour with a seam

**Rule.** Put behaviour in a service that extends `Context.Service`, with its implementation as a static `layer`, when a test needs to swap it for a fake or more than one part of the code calls it. Behaviour that one handler alone uses, and that its tests reach through the real binding, stays an `Effect.fn` that takes the binding as an argument.

**Why.** A service earns its keep as the seam a test swaps for a fake Layer, and as a requirement that shows in the type of every Effect that uses it. Where the test already runs against the real binding (local workerd with on-disk state), the binding is the seam and `env` already shows the requirement. A service there adds an interface, a Layer and a fake store that can drift away from the real one, all for no test that couldn't run without it.

**Source.** Effect 4.2.0, `node_modules/effect/AGENTS.md`, "Writing Effect services"; the narrowing is the studio's own (PR #36, the Worker's visit count).
