# The template runs Oxlint's correctness rules, and turns a rule off only by name, with its reason

The project template has two Oxlint configs: `.oxlintrc.json`, run by the lint gate, and `.oxlintrc.effect.json`, run by the effect gate. Both come from `create-foldkit-app` 0.41.0's `templates/base/`, which gives no reason for anything it turns off. Between them they now turn off one category and two rules, each kept for the reason below:

| Config | What is off | Origin | Reason |
| --- | --- | --- | --- |
| `.oxlintrc.effect.json` | the `correctness` category | Scaffold | The lint gate already runs Oxlint's correctness rules. With them on here too, a `debugger` statement fails both gates, so one fault would mark two gates FAIL. With them off, the Effect rules from the extended `@effect/tsgo` preset still fire: the `effect` fault in `scripts/template-faults.sh` passes. |
| `.oxlintrc.effect.json` | `effecttsgo/unstable-api-usage` | Scaffold | It flags every use of a module marked `@stability unstable`, which covers every `effect/ui` module the app is built on, `@effect/vitest` and `effect/http`. On the template it gives 35 warnings across five files, and under `--deny-warnings` the gate could never pass. |
| `.oxlintrc.effect.json`, for `vite.config.ts` only | `effecttsgo/experimental-api-usage` | Studio, in `ea9de87` (#25, PR #28) | The studio lints `vite.config.ts`, which the scaffold ignored. It loads `DevToolsVite` from `@effect/ui-devtools/node`, marked `@stability experimental`. The rule stays on for every other file. |

The scaffold also turned `correctness` off in `.oxlintrc.json`. That is reversed: it is `"error"` from this change on, so Oxlint's default correctness rules (`no-debugger`, `use-isnan` and the rest) run in the lint gate. On 2026-12-06 `pnpm check` passed on the template with it on, and no rule fired. The `lint_correctness` fault in `scripts/template-faults.sh`, a `debugger` statement, catches the category being switched off again.

Decided by the agent building #34 on 2026-12-06; the human may overrule it.

## Considered Options

- **Keep the main file's `correctness` off, as the scaffold has it.** The spec starts strictness at the scaffold's own settings, but the scaffold gives no reason for this one, the template's code already meets the rules, and without them `debugger` and `x == NaN` pass the lint gate silently.
- **Turn correctness on, and turn off by name any rule the template can't meet.** None had to be: nothing fired. Chosen.
- **Turn `unstable-api-usage` on with an exception list of the files using unstable modules.** Every project's UI is built from those modules, so the list would never shrink, which is what an exception list is for.
- **Ignore `vite.config.ts` in the effect gate, as the scaffold did.** It would hide every other Effect diagnostic in that file, not only the one with no stable alternative.

## Consequences

- A project's code must meet Oxlint's correctness rules. A rule a project can't meet is turned off by name in the template, with its reason added here, never by turning the category off.
- When Effect UI marks its modules stable, `unstable-api-usage` can be turned back on as a new check. The same holds for `experimental-api-usage` in `vite.config.ts` once `DevToolsVite` is stable.
- The `effect` fault's floating Effect now sits in a generator that yields once, because `require-yield` made the lint gate fail it too.
- A rule turned off later in either config is added to this record, or this ADR is superseded.
