# Test components with Stories and Scenes, and a few Plays

**Rule.** Test an Effect UI component's `update` with a `Story` and its view with a `Scene`, and keep `Play`s, which mount the whole tree, to a few.

**Why.** Stories and Scenes run without a runtime, so they are fast and pin down one behaviour each; Plays are slower and break for more reasons, so they cover only what needs the real tree.

**Source.** Effect 4.2.0, `node_modules/effect/ai-docs/src/90_ui/10_testing/LLMS.md`.
