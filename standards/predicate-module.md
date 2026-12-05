# Use the Predicate module for type guards

**Rule.** Use the helpers in Effect's `Predicate` module (`Predicate.isString`, `Predicate.isObject`, `Predicate.isTagged`) instead of writing your own `isString`-style guards.

**Why.** Hand-written guards drift and get subtly wrong (arrays as objects, `null` as an object); the library's are tested and compose with `Predicate.and` and `Predicate.or`.

**Source.** Effect 4.2.0, `node_modules/effect/AGENTS.md`, "Runtime type guards".
