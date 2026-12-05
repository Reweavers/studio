# No no-op messages

**Rule.** Never add a `Noop`-style message: a Command with nothing to report omits `success` or goes through `Command.asNoop`, and a mount returns `Component.noop`.

**Why.** Every message should say what happened; a `Noop` says nothing, so the message log loses the event and `update` gets a branch that hides it.

**Source.** Effect 4.2.0, `node_modules/effect/ai-docs/src/90_ui/01_basics/20_naming.ts`; also topstone, `FOLDKIT.md`.
