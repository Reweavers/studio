## Agent skills

### Issue tracker

Issues live in GitHub Issues on `Reweavers/studio`, worked with `gh`; blocking uses GitHub's native "blocked by" relation. See `docs/agents/issue-tracker.md`.

### Triage labels

Default vocabulary: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`, applied as GitHub labels. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.

## The studio

- Set up a machine: install [mise](https://mise.jdx.dev) and activate it in your shell, then run `mise install` in `template/`, which installs the root `mise.toml`'s tools too. Run anything that needs Node or pnpm from `template/`, such as `../scripts/template-faults.sh`: the root has neither. Where mise isn't active, as in an agent's shell, prefix the command with `mise exec --`. Why, and the order the workflows move to it: ADR 0009.
- The design is `docs/spec.md`; each ticket links the sections it builds on.
- Deliberate faults a ticket lists are shown live on `Reweavers/scratch`: see `docs/agents/live-faults.md`.
- Changing `template/`: run `scripts/template-faults.sh`. A new or changed gate in `template/scripts/check.sh` gets a `fault_<gate>` there.
- Changing a step script in `.github/workflows/prod.yml`, `preview.yml` or `destroy.yml`: run `scripts/deploy-faults.sh`. A new or changed outcome gets a `case_<what>` there; one the step must pass is named `allow_<what>`.
- Alchemy is in beta and its docs lag: for how it behaves, read its source in `template/node_modules/alchemy/src` and `template/node_modules/@alchemy.run/cloudflare/src`.
- Changing `scripts/ratchet-verdict.sh`: run `scripts/ratchet-faults.sh`. A new rule case gets a `case_<what>` there; one the verdict must pass is named `allow_<what>`.
- Changing `scripts/review-report.sh`, `scripts/review-diff.sh`, `scripts/review-gate.sh` or `scripts/review-reports.sh`: run `scripts/review-faults.sh`. A new report case gets a `case_<what>` there, named `allow_<what>` if `automated review` must pass it, or setting `want` to the conclusion it must reach otherwise, such as `neutral`; a new diff rule gets a `case_diff_<what>`; a new rule for whether a commit is reviewed gets a `case_gate_<what>`; a new rule for what counts as an earlier report gets a `case_reports_<what>`.
- Changing `scripts/upgrade-follow.sh` or `scripts/studio-owned.txt`: run `scripts/upgrade-faults.sh`, and `scripts/ratchet-faults.sh` for the list, which the ratchet verdict reads too. A new follow outcome gets a `case_<what>` there.
- Changing `standards/`: run `scripts/standards-check.sh`. A change to the check gets a `fault_<what>` in `scripts/standards-faults.sh`.
- A reusable workflow that asks for a permission its callers don't grant fails before it starts. Adding one goes in two PRs: the callers in `template/` grant it, and the projects' upgrade PRs merge; then the workflow asks for it.
- Changing `scripts/loose-ends-tally.sh`: run `scripts/loose-ends-faults.sh`. A new counting, window or comment rule gets a `case_<what>` there; one the tally must refuse is named `refuse_<what>`. A kind whose task gets built flips its `built` in the tally and is gathered in `scripts/loose-ends-gather.sh`, which has no faults script: run it against the organisation, read-only, and pipe it to the tally.
- Changing `scripts/implementer-pick.sh` or `scripts/implementer-post.sh`: run `scripts/implementer-faults.sh`. A new rule for which ticket is taken gets a `case_pick_<what>` there; a new posting text a `case_post_<what>`, or `case_refuse_<what>` for an outcome file the step must refuse.
- Changing `scripts/rework-gate.sh` or `scripts/rework-guard.sh`: run `scripts/rework-faults.sh`. A new rule for whether rework runs gets a `case_gate_<what>` there; a commit the guard must pass a `case_allow_<what>`, and one it must refuse a `case_refuse_<what>`.
- Changing `scripts/explore-pick.sh` or `scripts/explore-post.sh`: run `scripts/explore-faults.sh`. A new rule for which user report is taken gets a `case_pick_<what>` there; a new explore report text or label swap a `case_post_<what>`, or `case_refuse_<what>` for an outcome file the step must refuse.
- Changing `scripts/sharpen-gate.sh`, `scripts/sharpen-inputs.sh`, `scripts/sharpen-post.sh` or `scripts/sharpen-guard.sh`: run `scripts/sharpen-faults.sh`. A new rule for whether sharpen runs, or from when, gets a `case_gate_<what>` there; a new rule for what counts as an input a `case_inputs_<what>`; a new posting text a `case_post_<what>`, or `case_refuse_<what>` for an outcome the step must refuse; commits the guard must pass a `case_guard_allow_<what>`, and ones it must refuse a `case_guard_refuse_<what>`. `scripts/sharpen-gather.sh` has no faults script: run it against the organisation, read-only, and pipe it to `scripts/sharpen-inputs.sh`.
- `scripts/lib/` holds helpers the scripts source. Changing one: run the faults script of every script that sources it.
- Changing `scripts/studio-lint.sh`: run `scripts/studio-lint-faults.sh`. A new rule gets a `fault_<what>` there; a case the check must pass is named `allow_<what>`.
- To wait for CI on a commit, in the studio or a project, run `scripts/wait-for-runs.sh OWNER/REPO COMMIT` in the background: it reads workflow runs, because GitHub can leave a finished check "in progress" for good, plus checks made by the API such as `automated review`, and prints a failed job's errors and every job's notices, such as each gate's decision. Changing it: run `scripts/wait-faults.sh`.
- `scripts/setup-project.sh` creates a project and reads its settings back. A PR that changes `template/.github/labels.json` says to run it with `--labels` once merged (ADR 0002).

## Preferences

Don't use the "Co-Authored-By" line for commits
