# Read a tag with Predicate.isTagged or Match

**Rule.** Tell a tagged value's variants apart with `Predicate.isTagged` or `Match`, not by reading `._tag` directly.

**Why.** `Match` can be made exhaustive, so adding a variant fails the build wherever it is not yet handled, and `Predicate.isTagged` also works on an `unknown` value, where reading `._tag` does not type-check.

**Source.** topstone, `AGENTS.md` ("Lint rules"), where Oxlint's `no-underscore-dangle` enforces it; the project template does not turn that rule on, so here it is a review rule only.
