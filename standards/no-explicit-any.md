# No explicit any

**Rule.** Never write `any`: use `unknown` and decode or narrow it.

**Why.** `any` switches off type checking for everything the value touches, and spreads silently through inference.

**Source.** topstone, `.oxlintrc.json` (`typescript/no-explicit-any`), which the project template's lint gate also enforces.
