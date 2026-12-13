#!/usr/bin/env bash
#
# Proves that scripts/ratchet-verdict.sh passes what the ratchet rules allow
# and fails what they forbid, studio-owned files included.
#
# Each case builds a small project in a scratch git repo: a base commit, then
# a PR's head commit on top of it, plus the per-file results `pnpm check`
# would have written for the head. It runs the verdict on that PR and checks
# the outcome: a case `allow_*` must pass; any other case must fail and name
# its $expected reason. No case runs `pnpm check`: the results are inputs.
#
# Usage: scripts/ratchet-faults.sh [case ...]   (default: every case)

set -euo pipefail

studio_root="$(cd "$(dirname "$0")/.." && pwd)"
verdict="$studio_root/scripts/ratchet-verdict.sh"
work="$(mktemp -d "${TMPDIR:-/tmp}/ratchet-faults.XXXXXX")"
trap 'rm -rf "$work"' EXIT

HUMAN=yarrow
APP='reweavers-studio[bot]'

cases=(
  allow_clean
  caller_changed check_script_changed oxlint_config_changed stamp_changed caller_renamed
  allow_upgrade_changes_caller allow_adoption_changes_config app_changes_caller_off_branch
  new_file_fails changed_file_fails changed_listed_file_fails renamed_listed_file_fails
  changed_listed_file_still_listed allow_changed_listed_file_fixed
  stale_listing listing_of_missing_file
  allow_human_adds_entry other_adds_entry app_adds_entry_off_branch
  allow_adoption_adds_entry allow_upgrade_adds_entry allow_anyone_removes_entry
  allow_human_adds_exemption app_adds_exemption_off_branch exemption_without_reason
  allow_exempt_check_skipped list_for_whole_project_check exemption_for_unknown_check
  no_results_for_check
)

# ── Helpers for building a case ────────────────────────────────────────────

# write PATH [TEXT]: a file with that text (default: a passing line of code).
write() {
  mkdir -p "$(dirname "$1")"
  printf '%s\n' "${2:-export const x = 1}" >"$1"
}
# list CHECK PATH: add PATH to CHECK's exception list.
list() { printf '%s\n' "$2" >>"checks/exceptions/$1.txt"; }
# unlist CHECK PATH: remove PATH from CHECK's exception list.
unlist() {
  grep -vxF "$2" "checks/exceptions/$1.txt" >"checks/exceptions/$1.txt.new" || true
  mv "checks/exceptions/$1.txt.new" "checks/exceptions/$1.txt"
}
# exempt CHECK [REASON]: an exemption from CHECK, with its written reason.
exempt() {
  mkdir -p checks/exemptions
  printf '%s\n' "${2-Because this project has no tests to run.}" >"checks/exemptions/$1.md"
}
# fails CHECK PATH: the head's results say PATH fails CHECK.
fails() { printf '%s\n' "$2" >>"$results/failing/$1"; }
# base: commit what is there as the base; later edits are the PR's.
base() { commit base; }
commit() {
  git add -A
  git -c user.name=faults -c user.email=faults@localhost commit -qm "$1" --allow-empty
}

# A project as the setup script leaves it, committed as the base unless the
# case adds to it first, and per-file results in which every file passes.
fresh_project() {
  rm -rf "$work/project" "$work/results"
  mkdir -p "$work/project" "$work/results/failing"
  results="$work/results"
  cd "$work/project"
  git init -q -b main
  write .github/workflows/pr.yml 'name: pr'
  write .github/studio-stamp.json '{"commit": "abc"}'
  write scripts/check.sh 'echo checks'
  write .oxlintrc.json '{}'
  write src/a.ts
  write src/b.ts
  mkdir -p checks/exceptions
  local gate
  for gate in format types lint effect; do
    : >"checks/exceptions/$gate.txt"
    : >"$results/failing/$gate"
    printf '%s\tfile\n' "$gate" >>"$results/checks"
  done
  for gate in install unit worker; do
    printf '%s\tproject\n' "$gate" >>"$results/checks"
  done
  author="$HUMAN"
  branch=feature
  expected=
}

# ── Cases ──────────────────────────────────────────────────────────────────
# Each runs in a fresh project. It may add to the base and call `base`, then
# makes the PR's changes and sets the head's results, the PR's $author and
# $branch, and the $expected reason. The harness commits the head.

case_allow_clean() {
  base
  write src/a.ts 'export const x = 2'
}

# Studio-owned files: the callers, the baseline check configs and the stamp.
case_caller_changed() {
  base
  write .github/workflows/pr.yml 'name: pr, changed'
  expected='.github/workflows/pr.yml: studio-owned'
}

case_check_script_changed() {
  base
  write scripts/check.sh 'echo fewer checks'
  expected='scripts/check.sh: studio-owned'
}
case_oxlint_config_changed() {
  base
  write .oxlintrc.json '{"rules": {}}'
  expected='.oxlintrc.json: studio-owned'
}
case_stamp_changed() {
  base
  write .github/studio-stamp.json '{"commit": "def"}'
  expected='.github/studio-stamp.json: studio-owned'
}
case_caller_renamed() {
  # A rename away counts: the caller is gone from its place.
  base
  git mv .github/workflows/pr.yml .github/workflows/old-pr.yml
  expected='.github/workflows/pr.yml: studio-owned'
}
# The Worker test and its config are studio-owned; the project's own Worker
# tests, in test/worker.project.ts, are the project's (ADR 0006).
case_worker_test_changed() {
  write test/worker.test.ts 'deploy and test'
  base
  write test/worker.test.ts 'deploy, and test less'
  expected='test/worker.test.ts: studio-owned'
}
case_worker_config_changed() {
  write vitest.worker.config.ts 'export default {}'
  base
  write vitest.worker.config.ts 'export default { test: {} }'
  expected='vitest.worker.config.ts: studio-owned'
}
case_allow_project_worker_tests_changed() {
  write test/worker.project.ts 'export default () => {}'
  base
  write test/worker.project.ts 'export default () => undefined'
}
case_allow_upgrade_changes_caller() {
  base
  write .github/workflows/pr.yml 'name: pr, upgraded'
  write .github/studio-stamp.json '{"commit": "def"}'
  author="$APP" branch=studio/upgrade
}
case_allow_adoption_changes_config() {
  base
  write .oxlintrc.json '{"rules": {"stricter": "error"}}'
  author="$APP" branch=studio/adopt-lint-stricter
}
case_app_changes_caller_off_branch() {
  # The studio app, but not on an adoption or upgrade branch.
  base
  write .github/workflows/pr.yml 'name: pr, changed'
  author="$APP" branch=studio/12-some-ticket
  expected='.github/workflows/pr.yml: studio-owned'
}

# Rule 1: a new or changed file must pass every check, even if listed.
case_new_file_fails() {
  base
  write src/c.ts
  fails lint src/c.ts
  expected='src/c.ts: new or changed, so it must pass lint'
}

case_changed_file_fails() {
  base
  write src/a.ts 'export const x = 1 as number'
  fails types src/a.ts
  expected='src/a.ts: new or changed, so it must pass types'
}
case_changed_listed_file_fails() {
  # Listed at the base, changed, still failing, and taken off the list.
  list lint src/a.ts
  base
  write src/a.ts 'export const x = 2 as number'
  unlist lint src/a.ts
  fails lint src/a.ts
  expected='src/a.ts: new or changed, so it must pass lint'
}
case_renamed_listed_file_fails() {
  # A rename is a change: the new path must pass, though only the old was
  # listed.
  list format src/a.ts
  base
  git mv src/a.ts src/c.ts
  unlist format src/a.ts
  fails format src/c.ts
  expected='src/c.ts: new or changed, so it must pass format'
}

# Rule 2: a PR that changes a listed file must make it pass and remove it.
case_changed_listed_file_still_listed() {
  list effect src/a.ts
  base
  write src/a.ts 'export const x = 2'
  expected="src/a.ts: changed, so take it off effect's exception list"
}
case_allow_changed_listed_file_fixed() {
  list effect src/a.ts
  base
  write src/a.ts 'export const x = 2'
  unlist effect src/a.ts
  author=someone-else
}

# Rule 3: a listed file that already passes fails the job as stale.
case_stale_listing() {
  # b.ts is listed, untouched by the PR, and passes.
  list lint src/b.ts
  base
  write src/a.ts 'export const x = 2'
  expected="src/b.ts: passes lint, so its listing is stale"
}
case_listing_of_missing_file() {
  # A deleted file passes every check.
  list lint src/b.ts
  base
  git rm -q src/b.ts
  expected="src/b.ts: passes lint, so its listing is stale"
}

# Rule 4: removing entries is always allowed. Adding one, to a list or as an
# exemption, needs the human, or the studio app on an adoption or upgrade
# branch. Each added entry is otherwise valid: b.ts fails, untouched.
add_entry() {
  base
  list lint src/b.ts
  fails lint src/b.ts
}
case_allow_human_adds_entry() { add_entry; }
case_other_adds_entry() {
  add_entry
  author=someone-else
  expected="src/b.ts: added to lint's exception list"
}
case_app_adds_entry_off_branch() {
  add_entry
  author="$APP" branch=studio/ratchet-src-b-ts
  expected="src/b.ts: added to lint's exception list"
}
case_allow_adoption_adds_entry() {
  add_entry
  author="$APP" branch=studio/adopt-lint
}
case_allow_upgrade_adds_entry() {
  add_entry
  author="$APP" branch=studio/upgrade
}
case_allow_anyone_removes_entry() {
  list lint src/b.ts
  exempt unit
  base
  unlist lint src/b.ts
  git rm -q checks/exemptions/unit.md
  author="$APP" branch=studio/12-some-ticket
}
case_allow_human_adds_exemption() {
  base
  exempt unit
}
case_app_adds_exemption_off_branch() {
  base
  exempt unit
  author="$APP" branch=studio/12-some-ticket
  expected='checks/exemptions/unit.md: an exemption from unit added'
}
case_exemption_without_reason() {
  base
  exempt unit ''
  expected='checks/exemptions/unit.md: an exemption needs its written reason'
}

# Exemptions and the checks the lists name.
case_allow_exempt_check_skipped() {
  # lint is exempt, so pnpm check skipped it and wrote no lint results.
  exempt lint 'Because the project lints with its own config.'
  base
  rm "$results/failing/lint"
  write src/c.ts
}
case_list_for_whole_project_check() {
  # unit judges the whole project: a list can't name its files.
  base
  write checks/exceptions/unit.txt src/a.ts
  expected="checks/exceptions/unit.txt: unit isn't a per-file check"
}
case_exemption_for_unknown_check() {
  base
  exempt lnit
  expected="checks/exemptions/lnit.md: lnit isn't a baseline check"
}
case_no_results_for_check() {
  # pnpm check stopped before the lint gate wrote its results.
  base
  rm "$results/failing/lint"
  expected="lint: no results"
}

# ── Run ────────────────────────────────────────────────────────────────────

if (($# > 0)); then
  cases=("$@")
fi
for name in "${cases[@]}"; do
  if ! declare -F "case_$name" >/dev/null; then
    echo "No case named $name." >&2
    exit 2
  fi
done

indent() { sed "s/^/       /"; }

wrong=0
for name in "${cases[@]}"; do
  fresh_project
  # Called directly, not in $(...), so a failed edit stops the script.
  "case_$name"
  commit head
  status=0
  output="$(bash "$verdict" --base HEAD^ --head HEAD --results "$results" \
    --author "$author" --branch "$branch" --human "$HUMAN" --app "$APP" 2>&1)" || status=$?
  if [[ "$name" == allow_* ]]; then
    if ((status == 0)); then
      echo "ok     $name"
    else
      echo "WRONG  $name: the verdict failed (exit $status):"
      indent <<<"$output"
      wrong=1
    fi
  elif ((status == 0)); then
    echo "WRONG  $name: the verdict passed"
    indent <<<"$output"
    wrong=1
  elif ((status != 1)); then
    echo "WRONG  $name: the verdict broke (exit $status):"
    indent <<<"$output"
    wrong=1
  elif [[ "$output" != *"$expected"* ]]; then
    echo "WRONG  $name: the verdict failed without naming '$expected':"
    indent <<<"$output"
    wrong=1
  else
    echo "ok     $name"
  fi
done

exit $wrong
