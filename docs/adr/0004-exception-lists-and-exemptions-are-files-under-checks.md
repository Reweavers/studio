# Exception lists are one text file per per-file check, and an exemption is one Markdown file holding its reason, both under `checks/`

A project keeps its exception lists and exemptions in a `checks/` folder at its root, which it owns under the ratchet rules:

- `checks/exceptions/<check>.txt` is the exception list for one baseline check: one path from the project root per line, blank lines ignored. The project template ships one empty list for each per-file check (`format`, `types`, `lint`, `effect`), so a new project starts with every list empty.
- `checks/exemptions/<check>.md` is an exemption from one baseline check. Its content is the written reason, and an empty one fails the checks job. The template ships none.

Only the per-file checks have exception lists. The whole-project checks (`install`, `unit`, `worker`) judge the project as a whole, so no file can be listed for them: the spec's adoption section already accepts them as-is or exempts them, and a list file for one fails the checks job. `scripts/check.sh` names each check as per-file or whole-project, and the verdict reads that from its results rather than keeping its own list.

The files a project never changes are named in `scripts/ratchet-verdict.sh` in the studio repo (since ADR 0005, in `scripts/studio-owned.txt`, which the verdict reads): the five caller workflows (whether or not the project has them yet), `scripts/check.sh`, `tsconfig.json`, `.oxfmtrc.json`, `.oxlintrc.json`, `.oxlintrc.effect.json` and the stamp `.github/studio-stamp.json`. Only the studio app changes them, in an adoption PR (`studio/adopt-<check>`) or an upgrade PR (`studio/upgrade`). The Vitest configs are left to the project: they say where its tests live, not how strict a check is.

The human and the studio app are named to the checks job by the organisation variables `STUDIO_HUMAN_LOGIN` and `STUDIO_APP_LOGIN`.

Decided by the agent building #4 on 2026-12-06; the human may overrule it.

## Considered Options

- **One JSON or YAML file holding every list and exemption.** One file to find, but every change to any list would touch the same file, and oxfmt formats JSON and YAML, so a list would also have to stay formatted. A list per check, one path per line, diffs line by line: an added line is an added entry, which is what rule 4 counts.
- **An exception list for every baseline check, the whole-project ones included.** It reads the ticket's "each baseline check has one exception list" most literally, but a list for the unit tests would have nothing it could hold.
- **Exemptions as a field in a config file.** A Markdown file per exemption makes the written reason the whole file, so a reason can't be left out by accident, and the folder's listing is the list of exemptions.
- **Lists inside `.github/`, beside the stamp.** `.github/` holds studio-owned files; mixing the project's own files in would blur which is which.
- **The verdict in the project, as a template script.** Simpler wiring, but a PR could change what judges it. The checks job checks the verdict out of the studio repo's `main` instead, and runs `scripts/check.sh` itself rather than `pnpm check`, because `package.json`'s `check` entry is the project's to change.

## Consequences

- `pnpm check` passes a per-file check when every file it fails on is listed, and skips an exempt check, printing `EXEMPT`. It can't see the PR, so rules 1 to 4 and the studio-owned files are judged only in the checks job, by `scripts/ratchet-verdict.sh`; `scripts/ratchet-faults.sh` proves each rule case.
- Until the upgrade's project leg is built (#15), a project follows a template change only through a PR the studio app opens on `studio/upgrade`: a PR from the human that changes a studio-owned file fails the checks job.
- A new per-file baseline check needs a parser in `scripts/check.sh` for the files its output names, and a `<check>_listed` fault in `scripts/template-faults.sh`.
- A new caller workflow or check config in the template is added to the studio-owned list, now `scripts/studio-owned.txt` (ADR 0005), or it is the project's to change.
