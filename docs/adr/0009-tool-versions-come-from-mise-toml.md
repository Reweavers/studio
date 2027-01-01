# Tool versions come from mise.toml, for local checkouts and CI

`template/mise.toml` pins Node and pnpm, and each project has its own copy; the studio root's `mise.toml` pins the tools the studio's scripts use. A local checkout gets them with `mise install`, and CI with `jdx/mise-action`, from the same file. Until now CI read `.node-version` and `packageManager` while a local checkout ran whatever Homebrew last installed, so a Homebrew upgrade of Node broke local `pnpm check` with CI still green (#89). `engines` stays, as the check that a wrong Node fails fast. Decided by the agent building #89 on 2027-01-01, from the option the ticket recommends; the human may overrule it.

## Considered Options

- **mise, for local and CI.** Chosen. One list.
- **mise or fnm for Node only, locally.** The smallest change, but pnpm, actionlint and bash still drift.
- **By hand, with `brew pin node`.** Relies on remembering, which is what failed.

## Rollout

A reusable workflow that installs from `mise.toml` fails in a project without one, so the order is:

1. The studio gets both files, and its own `pr.yml` (actionlint) and `template-faults.yml` install from them. `.node-version` stays until step 3.
2. Every project gets `template/mise.toml`, by a PR of its own: it is in the pinned set, which no upgrade delivers until #15.
3. `checks.yml`, `preview.yml`, `prod.yml`, `destroy.yml`, `implementer.yml`, `rework.yml`, `explore.yml` and `sharpen.yml` install from it. `.node-version` goes from the template, and `mise.toml` takes its place in `scripts/review-diff.sh`, `scripts/loose-ends-gather.sh` and the spec.
4. Each project drops its `.node-version`.

## Consequences

- `scripts/studio-lint.sh` fails if the template's `mise.toml` disagrees with `engines` or `packageManager`.
- `destroy.yml` and `rework.yml` check out a PR's own last commit, so a PR branched before its project had `mise.toml` must take in `main` first.
- The scripts run on the runner's own bash, jq and gh in CI, in the projects as in the studio. The root file pins what `ubuntu-latest` carried on 2027-01-01, so a local run is close to CI's, but nothing moves those pins when the runner image moves.
- bash is not in mise's registry, so it comes from conda-forge. Its newest there is 5.3, against the runner's 5.3.9.
- A workflow names the tools it installs (`install_args`), since mise run in `template/` reads the root file as well.
