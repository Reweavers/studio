# Standards

The rules automated review holds every project's code to, one rule per file. Review reads this index first, then the standards a diff touches, and links each finding to the standard it rests on. Each file states its **Rule.**, **Why.** it matters and its **Source.**; `scripts/standards-check.sh` checks that this index and the files agree.

Standards are added, changed and retired by the sharpen task's PRs, which the human edits and merges ([spec: Sharpen](../docs/spec.md#sharpen)). A rule a baseline check already enforces is still listed, so a finding can cite why it matters.

## Effect

- [Effect.gen inline, Effect.fn for reusable functions](effect-gen-and-effect-fn.md)
- [Fail with return yield*](return-yield-errors.md)
- [Effect.tryPromise for a Promise that can reject](try-promise-when-it-can-reject.md)
- [Errors are tagged Schema classes](tagged-errors.md)
- [Parse untrusted data with Schema](schema-for-untrusted-data.md)
- [Services for behaviour with a seam](services-for-behaviour.md)
- [Use the Predicate module for type guards](predicate-module.md)
- [Read a tag with Predicate.isTagged or Match](read-tags-with-predicate-or-match.md)
- [DateTime and Clock, not Date](datetime-not-date.md)
- [One combinator over a filter-then-map chain](filtermap-over-filter-then-map.md)
- [Test Effect code with @effect/vitest](effect-vitest.md)
- [The installed Effect is the truth](installed-effect-is-the-truth.md)

## Effect UI

- [Messages are facts, named in the past tense](messages-are-facts.md)
- [No no-op messages](no-noop-message.md)
- [I/O goes in Commands; init, update and view stay pure](io-in-commands.md)
- [Test components with Stories and Scenes, and a few Plays](stories-and-scenes.md)

## Cloudflare Workers and Alchemy

- [No request-scoped state in module scope](no-request-state-in-globals.md)
- [Secrets never appear in source](no-secrets-in-source.md)
- [Resolve Alchemy Config when the Worker is constructed](alchemy-config-at-construction.md)
- [Stream bodies; cap the size of any you read whole](stream-large-bodies.md)
- [waitUntil only for work after the response](waituntil-for-after-the-response.md)
- [Bindings, not REST APIs, for Cloudflare services](bindings-not-rest.md)
- [A Worker test checks each response's status and body](worker-tests-check-the-whole-response.md)

## TypeScript and linting

- [No type assertions](no-type-assertions.md)
- [No explicit any](no-explicit-any.md)
- [An unused binding starts with an underscore](unused-bindings-start-with-underscore.md)
- [Suppress one line, never the rule](suppress-one-line-not-the-rule.md)
- [Every lint rule the studio turns off is recorded with its reason](rules-turned-off-are-recorded.md)

## Writing

- [Use the glossary's words](glossary-vocabulary.md)
- [Each step of a skill ends on a completion criterion](steps-end-on-done-when.md)
