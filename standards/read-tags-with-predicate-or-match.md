# Read a tag with Predicate.isTagged or Match

**Rule.** Tell a tagged value's variants apart with `Predicate.isTagged` or `Match`, not by reading `._tag` directly.

**Why.** Both narrow the type for the rest of the branch, and `Match` can be made exhaustive, so adding a variant fails the build where it is not yet handled.

**Source.** topstone, `AGENTS.md` ("Lint rules"), where Oxlint's `no-underscore-dangle` forces it.
