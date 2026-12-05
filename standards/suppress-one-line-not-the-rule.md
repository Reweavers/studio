# Suppress one line, never the rule

**Rule.** When one site is a deliberate exception to a lint rule, suppress that line only, with `// oxlint-disable-next-line <rule>` or `// @effect-diagnostics-next-line <rule>:off` and a reason, and never turn the rule off in a config.

**Why.** A line suppression is visible in review where it happens, while a config change silently stops the check everywhere; turning a rule off is the human's decision.

**Source.** topstone, `AGENTS.md` ("Lint rules") and `docs/adr/0005-pedantic-linting.md`.
