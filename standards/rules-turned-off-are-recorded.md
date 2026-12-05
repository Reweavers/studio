# Every lint rule turned off is recorded with its reason

**Rule.** A lint rule or Effect diagnostic turned off in a project's config is named, with the reason, in a record the project keeps, such as an ADR.

**Why.** The config then doubles as the record of what the project disagrees with, so nobody re-enables a rule that was dropped on purpose, or keeps one off that no longer needs to be.

**Source.** topstone, `docs/adr/0005-pedantic-linting.md`.
