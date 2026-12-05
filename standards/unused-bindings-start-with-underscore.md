# An unused binding starts with an underscore

**Rule.** Name a parameter, variable, caught error or destructured element that is deliberately unused with a leading `_`; delete one that is unused by accident.

**Why.** The underscore records the intent, so the linter can flag every other unused binding as the dead code or forgotten wiring it usually is.

**Source.** topstone, `.oxlintrc.json` (`no-unused-vars` with the `^_` ignore patterns), which the project template's lint gate also enforces.
