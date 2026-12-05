# A label added later reaches existing projects through a run by hand

The seven labels the tasks use are listed once, in the project template's `.github/labels.json`. When a studio PR adds a label to that list or changes one, the human runs `scripts/setup-project.sh --labels` after merging it, which creates or updates every listed label on every project. A project is any repo in the organisation whose default branch holds the stamp file. The script never deletes a label: retiring one is done by hand, because a project may still have issues carrying it. Decided by the agent building #3 on 2026-12-04; the human may overrule it.

## Considered Options

- **The upgrade's project leg syncs labels.** It already runs on every project after a template change, but its token has no Issues permission, and label changes would wait behind its triggers (a change to the pinned set or the callers) and behind an unmerged upgrade PR.
- **The loose-ends task counts missing labels.** It would show the gap but not close it, and it reads only.
- **A run by hand.** Labels change rarely, the script is idempotent, and the human merges every studio PR anyway. Chosen.

## Consequences

- A studio PR that changes `template/.github/labels.json` says in its body to run `scripts/setup-project.sh --labels` once merged.
- Until the human runs it, an issue form or task that applies the new label in an existing project silently gets no label.
