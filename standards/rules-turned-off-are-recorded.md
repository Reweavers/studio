# Every lint rule the studio turns off is recorded with its reason

**Rule.** A lint rule or Effect diagnostic turned off in the project template's check configs is named, with its reason, in an ADR in the studio repo.

**Why.** The configs then double as the record of what the studio disagrees with, so nobody re-enables a rule that was dropped on purpose, or keeps one off that no longer needs to be.

**Source.** topstone, `docs/adr/0005-pedantic-linting.md`, rewritten for the studio, which owns every project's check configs.
