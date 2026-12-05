# Messages are facts, named in the past tense

**Rule.** Name an Effect UI message as a fact about what happened, verb first in the past tense (`ClickedDelete`, `UpdatedTitle`, `SucceededDeleteNote`), never as an instruction such as `SetTitle` or `Save`.

**Why.** `update` decides what a fact means for the current Model; a message named as a command moves that decision into the view and hides why the state changed when reading the message log.

**Source.** Effect 4.2.0, `node_modules/effect/ai-docs/src/90_ui/01_basics/20_naming.ts`, which follows [Foldkit's message naming](https://foldkit.dev/best-practices/messages); also topstone, `FOLDKIT.md`.
