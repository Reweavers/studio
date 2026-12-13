# Agent Development Notes

This is an [Effect UI](https://ui.effect.website) app. Before writing any code in this project, read the Effect UI guides that ship with the installed `effect` package, in `node_modules/effect/ai-docs/src/90_ui/`: start with `index.md`, then `01_basics/LLMS.md`, then the guide for the task at hand. They cover the architecture, the APIs, and the conventions the project is built on. `node_modules/effect/AGENTS.md` covers Effect itself. Effect UI is in public preview: where the guides and the installed package disagree, the package's types are the truth.

The dev server (`pnpm dev`) runs `@effect/ui-devtools`: an inspector overlay in the page, and an MCP server that `.mcp.json` points agents at, for reading the app's Models and message log. Reach for it before adding `console.log` when the question is about state or message flow. `node_modules/@effect/ui-devtools/README.md` describes its tools.

## Project Notes

Domain vocabulary, deployment steps, local conventions that differ from Effect UI's defaults: write them here.

### Layout

- `src/`: the Effect UI app. `src/main.ts` mounts it in the browser, and each component sits beside its `.story.test.ts` and `.scene.test.ts`. `src/worker.ts` is the Cloudflare Worker entry: it answers `/api/*` and hands every other request to the app's static assets.
- `alchemy.run.ts`: the Alchemy stack. It declares the Website, its bindings and the state store, which is on disk under `ALCHEMY_DEV=1` and in the Cloudflare account otherwise.
- `test/`: the Worker test, which deploys the stack and calls it over HTTP. The studio owns `test/worker.test.ts`, which checks what the studio's workflows rely on and then runs this project's own Worker tests from `test/worker.project.ts`. Add Worker tests there, or in modules it calls: the Worker gate fails on any other test file under `test/`.

### Deploys

Every PR deploys its own preview, stage `pr-<n>`, to the preview account and runs the Worker tests against it; closing the PR removes the stage. Every merge to `main` deploys stage `prod` to the production account and checks that its URL answers. Both run in CI only: never deploy from a laptop. A preview is public and holds only test data, and the Worker tests run there with whatever a stage kept from earlier pushes, so they must not assume an empty store.

The stack is named after the project, from `package.json`'s `name`: the state store that names its stages is shared by every project in an account. Mark each resource that holds data (a KV namespace, D1 database or R2 bucket) with `retainInProduction` in `alchemy.run.ts`, as `Visits` is, so a mistaken destroy of `prod` leaves users' data in place.

### Checks

Run `pnpm check` before you finish; `scripts/check.sh` lists the gates it runs. Warnings fail. The Worker gate runs with no Cloudflare credentials, from the environment or `~/.alchemy`, so a resource that needs the real cloud (one marked `Alchemy.remote()`) fails it.

The studio owns `scripts/check.sh`, the check configs, the Worker test and its config, and the caller workflows, and changes them through upgrade and adoption PRs: a PR that changes one fails the checks job. Make a failing check pass by changing the code.

A file on an exception list in `checks/exceptions/` is one a check isn't enforced on yet. A file you change must pass every check even if it is listed, and you take it off the list in the same PR. Never add a file to a list or add an exemption: only the human does. `checks/README.md` has the rules.

### Alchemy

Alchemy v2 is a beta. https://alchemy.run/llms.txt indexes its docs; add `.md` to a page's URL to get it as Markdown. Where the docs and the pinned version disagree, `node_modules/alchemy/src` and `node_modules/@alchemy.run/*/src` are the truth.

### Dependencies

Every version is exact, and pnpm installs nothing published less than 3 days ago. Add a dependency with `pnpm add <package>@<version>`, which saves it without a range.

The only exceptions to the release age are exact versions (`package@version`) in `minimumReleaseAgeExclude` in `pnpm-workspace.yaml`, never a name or a range. The studio adds them, each with the human's explicit permission for that version, and removes them once they are 3 days old. A project never adds one: when a package you need is too new, pick an older version or wait.
