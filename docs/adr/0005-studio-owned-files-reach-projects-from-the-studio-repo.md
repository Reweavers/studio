# Studio-owned files reach projects from a studio workflow, ahead of the upgrade's project leg

A merge to the studio repo's `main` that changes `template/` runs `upgrade-projects.yml` in the studio repo. For each project it brings the studio-owned files and the stamp up to that commit and opens one upgrade PR as the studio app on `studio/upgrade`. That is the PR the ratchet already allows, so it merges with no bypass. The spec runs the project leg from each project's `issues.yml`, dispatched with `task: upgrade`; this slice runs from the studio repo instead, so a project needs nothing installed to receive it, including the `issues.yml` this would deliver. It is model-free and follows only the studio-owned files: the pinned set, the lockfile, exception lists and the harness step stay with #15, which decides whether the leg moves into the projects. Decided by the agent building #49 on 2026-12-09, at the human's request after every template change so far needed a hand-made exception on `scratch`; the human may overrule it.

## Considered Options

- **Wait for #15.** The spec's project leg, complete. It is blocked on the studio leg (#14), and until then each template change needs a hand-made exception in every project: a bypass on a ruleset that `setup-project.sh --check` reports as WRONG.
- **An admin bypass for each upgrade.** Works for one project, scales with projects times changes, and leaves the ruleset open for a minute each time.
- **This slice in each project's `issues.yml`.** As the spec has it, but no project has an `issues.yml` yet, so the first upgrade that delivers one would itself need an exception.
- **This slice in the studio repo.** Chosen. One workflow, the studio app's token minted per project, nothing to install in projects.

## Consequences

- The studio-owned paths are one list, `scripts/studio-owned.txt`, that the follow step and the ratchet verdict both read. It moves out of `scripts/ratchet-verdict.sh`, where ADR 0004 placed it. A project's copy of a path the template lacks is removed.
- A project is up to date when its studio-owned files are the template's, whatever commit its stamp names: a studio change that touches none of them opens no PR and leaves the stamp where it is.
- A `studio/upgrade` branch with a commit not by the studio app is the human's, and the workflow leaves it alone. Clicking "Update branch" on the PR counts as such a commit.
- The project listing reads with the run's own token, which sees only public repos. Projects are created public; a private one would be missed until the listing uses the studio app's token.
- When #15 lands, its follow step takes over from `scripts/upgrade-follow.sh` or calls it, and this workflow either dispatches `task: upgrade` or is retired.
