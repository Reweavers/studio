# Parse untrusted data with Schema

**Rule.** Decode every value from outside the program (a request body, a URL, storage, an API response) with `Schema`, never with hand-written predicates or manual parsing.

**Why.** A Schema is one declaration that both validates and types the value, so the type cannot drift from the check, and a bad input fails with a typed error instead of a crash further in.

**Source.** Effect 4.2.0, `node_modules/effect/AGENTS.md`, "Defining schemas and domain models".
