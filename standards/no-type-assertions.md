# No type assertions

**Rule.** Never assert a type with `as` or `<T>`: decode with `Schema`, narrow with a guard, or fix the type where it is made.

**Why.** An assertion tells the compiler to stop checking, so the bug it hides surfaces at run time far from the cast.

**Source.** topstone, `.oxlintrc.json` (`typescript/consistent-type-assertions` with `assertionStyle: never`), which the project template's lint gate also enforces.
