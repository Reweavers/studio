# Deploy checks wait for the commit the deploy built, not Alchemy's versionId

The deploy hands the Worker the commit it builds, `GITHUB_SHA`, as a plain variable, `STUDIO_COMMIT`, and `/api/version` answers it beside the version id: `{ "id", "commit" }`. `prod.yml`'s smoke check waits until the production URL answers that commit, and the Worker test's "answers its version" waits for it on a real stage, where `preview.yml` sets it. Neither reads the stack's `versionId` output any more, and the template drops it. Locally `STUDIO_COMMIT` is unset and the Worker answers `dev`. Decided with the human in #79 on 2026-12-21.

The check exists because right after a deploy the version before can still answer, so a check that only expects a 200 can pass on the old code while the new code is broken. It needs to know that the code answering is the code being deployed. The `versionId` output said so only if Alchemy read it right: after a plain upload, Alchemy 2.0.0-beta.88 takes it from the first entry of Cloudflare's deployments list, which can still be the version before. On 2026-12-20 it saved the old id on `scratch`, the smoke check waited 5 minutes for a version that was never coming, and a re-run with nothing to change read the same saved id and failed again. The commit is known to the workflow before it deploys, and a re-run of the job keeps it.

## Considered Options

- **Read Cloudflare's deployments in the workflow.** The same list Alchemy reads, with the same lag, one step later.
- **Fix Alchemy.** It waits on a release, and the wrong saved id stays until the next upload.
- **Our own id, the commit.** Chosen.

## Consequences

- Every merge uploads a new version, because the variable changes with each commit.
- The check proves the commit, not this exact upload: a re-deploy of the same commit that changed only a setting would pass on the version before.
- The commit is public at `/api/version`, as the repo is.
- On a PR, `GITHUB_SHA` is GitHub's merge commit, which is also what `actions/checkout` checks out, so the code deployed and the value expected agree.
- `alchemy.run.ts` and `src/worker.ts` are the project's own, so no upgrade brings this to a project made before it: `scratch`, the only one, took it in a hand PR before the studio's checks switched. A project made from the template has it.
- It updates ADR 0006's "answers its version", which waited for the `versionId` output.
