# Suppress one line, never the rule

**Rule.** When one line is a deliberate departure from a lint rule, suppress that line only, with `// oxlint-disable-next-line <rule>` or `// @effect-diagnostics-next-line <rule>:off` and a reason, and never turn the rule off in a config.

**Why.** A line suppression is visible in review where it happens, while a config change silently stops the check everywhere; the check configs are the studio's, and a project opts out of a whole check only through an exemption the human grants.

**Source.** topstone, `AGENTS.md` ("Lint rules") and `docs/adr/0005-pedantic-linting.md`.
