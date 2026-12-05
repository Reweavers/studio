# I/O goes in Commands; init, update and view stay pure

**Rule.** In an Effect UI component, do I/O only in a `Command.Service` (or a mount or subscription) that `update` issues with `.run`, and keep `init`, `update` and `view` pure.

**Why.** Pure `update` and `view` can be tested with a Story or a Scene without a runtime, and the Command's Layer is the one place a test swaps the real service for a fake.

**Source.** Effect 4.2.0, `node_modules/effect/ai-docs/src/90_ui/index.md`, and `node_modules/effect/ai-docs/src/90_ui/01_basics/LLMS.md`, "Writing a component".
