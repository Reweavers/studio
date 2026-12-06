# Exception lists and exemptions

The project owns this folder, under the ratchet rules below. The baseline checks themselves, in `scripts/check.sh` and the check configs, are the studio's.

## Exception lists

`exceptions/<check>.txt` lists the files a per-file baseline check (`format`, `types`, `lint`, `effect`) is not yet enforced on: one path from the project root per line. `pnpm check` passes that check when every file it fails on is listed. A new project starts with every list empty.

## Exemptions

`exemptions/<check>.md` opts the project out of one baseline check entirely, and its content is the written reason. `pnpm check` skips that check. Only the human grants one.

## The ratchet rules

The checks job enforces them on every PR, beyond what `pnpm check` can see:

1. A new or changed file must pass every check, even if it is listed. A rename counts as a change.
2. A PR that changes a listed file must make it pass and take it off the list.
3. A listed file that already passes fails the job as stale.
4. Removing entries is always allowed. Adding a file to a list, or adding an exemption, fails unless the human opened the PR, or the studio app opened it as an adoption or upgrade PR.

So make a failing file pass by changing the code, and take it off the list in the same PR.
