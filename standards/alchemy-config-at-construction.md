# Resolve Alchemy Config when the Worker is constructed

**Rule.** In an Alchemy Worker written as an Effect, `yield*` each `Config` value in the outer construction `Effect.gen`, keep it in a `const`, and use that `const` in the request handler, never `yield*` the `Config` inside `fetch`.

**Why.** Alchemy binds only the Config read during construction to the deployed Worker; one first read inside `fetch` is never bound, so it works on a laptop and fails once deployed.

**Source.** Alchemy, [Secrets & Config](https://alchemy.run/environments/secrets).
