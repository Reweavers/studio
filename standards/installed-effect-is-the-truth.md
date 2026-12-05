# The installed Effect is the truth

**Rule.** Write against the Effect 4 that `node_modules/effect` holds, its `AGENTS.md`, `ai-docs/` and `.d.ts` files, never Effect 3 from memory: an API exists only if the installed package declares it.

**Why.** Effect 4 is newer than most of what models were trained on, and many names changed (`Array.filterMap` takes a `Result` callback, not an `Option` one), so code from memory compiles badly or not at all.

**Source.** topstone, `docs/adr/0001-vendor-effect-source.md` and `AGENTS.md` ("Effect 4"), rewritten for the installed package that the project template points agents at.
