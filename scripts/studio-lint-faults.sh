#!/usr/bin/env bash
#
# Proves that scripts/studio-lint.sh catches a sparse checkout that leaves
# out a file its scripts need, a task file that copies the studio-owned
# list, and template tool versions that disagree.
#
# Copies the studio's scripts, tasks, standards and workflows, and the
# template's files that name tool versions, to a scratch directory, runs the check on the clean copy (which must pass), then builds
# one case at a time on a fresh copy. A case `allow_*` must pass; a case
# `fault_*` must fail and name every line of $expected.
#
# Usage: scripts/studio-lint-faults.sh [case ...]   (default: every case)

# shellcheck disable=SC2016,SC2329 # cases write backticks and are called by name
set -euo pipefail

studio_root="$(cd "$(dirname "$0")/.." && pwd)"
check="$studio_root/scripts/studio-lint.sh"
work="$(mktemp -d "${TMPDIR:-/tmp}/studio-lint-faults.XXXXXX")"
trap 'rm -rf "$work"' EXIT

cases=(
  allow_helper_by_directory allow_task_points_at_list allow_task_names_template_copy
  fault_helper_left_out fault_list_left_out fault_helpers_helper_left_out
  fault_cd_pwd_neighbour_left_out fault_listed_path_missing fault_inline_sparse
  fault_task_names_owned fault_task_names_owned_under_studio
  fault_task_names_owned_beside_template
  allow_no_node_version
  fault_mise_node_behind fault_mise_pnpm_behind fault_package_manager_differs
  fault_node_version_differs fault_mise_node_not_exact fault_mise_pnpm_missing
)

# Drops the lines matching a pattern from a file.
drop() {
  sed -i.bak "\\|$2|d" "$1"
  rm "$1.bak"
}

# A sparse checkout's helper listed by its directory, not its file.
allow_helper_by_directory() {
  sed -i.bak 's|^\( *\)scripts/lib/logins.sh$|\1scripts/lib/|' .github/workflows/rework.yml
  rm .github/workflows/rework.yml.bak
}
# A task naming the list itself, and names that only look like owned paths.
allow_task_points_at_list() {
  printf '%s\n' '- Read `.studio/scripts/studio-owned.txt`.' \
    '- Your tests go in `test/worker.project.ts`; see `tsconfig.json.example`.' >>tasks/implementer/task.md
}

fault_helper_left_out() {
  drop .github/workflows/rework.yml '^ *scripts/lib/logins.sh$'
  expected=(".github/workflows/rework.yml:" "lists scripts/rework-gate.sh, which needs scripts/lib/logins.sh")
}
fault_list_left_out() {
  # ratchet-verdict.sh reads studio-owned.txt from beside itself.
  drop .github/workflows/checks.yml '^ *scripts/studio-owned.txt$'
  expected=(".github/workflows/checks.yml:" "lists scripts/ratchet-verdict.sh, which needs scripts/studio-owned.txt")
}
fault_helpers_helper_left_out() {
  # A helper that sources a helper of its own.
  echo 'true' >scripts/lib/extra.sh
  printf '%s\n' 'source "$(dirname "${BASH_SOURCE[0]}")/extra.sh"' >>scripts/lib/logins.sh
  expected=(".github/workflows/rework.yml:" "lists scripts/lib/logins.sh, which needs scripts/lib/extra.sh")
}
fault_cd_pwd_neighbour_left_out() {
  # here="$(cd "$(dirname "$0")" && pwd)" and then "$here/X", in a new workflow.
  cat >.github/workflows/gather.yml <<'YML'
on: workflow_dispatch
jobs:
  gather:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v6
        with:
          sparse-checkout: |
            scripts/loose-ends-gather.sh
            scripts/list-projects.sh
          sparse-checkout-cone-mode: false
YML
  expected=(".github/workflows/gather.yml:8:" "lists scripts/loose-ends-gather.sh, which needs scripts/studio-owned.txt")
}
fault_listed_path_missing() {
  sed -i.bak 's|^\( *\)scripts/rework-gate.sh$|\1scripts/rework-gait.sh|' .github/workflows/rework.yml
  rm .github/workflows/rework.yml.bak
  expected=(".github/workflows/rework.yml:" "lists scripts/rework-gait.sh, which does not exist")
}
fault_inline_sparse() {
  # A shape the check can't read must fail it, not slip past.
  cat >.github/workflows/inline.yml <<'YML'
on: workflow_dispatch
jobs:
  inline:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v6
        with:
          sparse-checkout: scripts/rework-gate.sh
YML
  expected=(".github/workflows/inline.yml:8: sparse-checkout is not a '|' block")
}
fault_task_names_owned() {
  printf '%s\n' '- Never change `scripts/check.sh`.' >>tasks/implementer/task.md
  expected=("tasks/implementer/task.md:" "names scripts/check.sh, a studio-owned file")
}
# The template's copy is the source, which a studio task reads on purpose.
allow_task_names_template_copy() {
  printf '%s\n' '- Read `template/scripts/check.sh` and `template/.oxlintrc.json`.' >>tasks/implementer/task.md
}
# The template's copy taken out, the project's copy on the same line still counts.
fault_task_names_owned_beside_template() {
  printf '%s\n' '- Compare `template/scripts/check.sh` with `scripts/check.sh`.' >>tasks/implementer/task.md
  expected=("tasks/implementer/task.md:" "names scripts/check.sh, a studio-owned file")
}
fault_task_names_owned_under_studio() {
  printf '%s\n' '- Leave .studio/.oxlintrc.json alone.' >>tasks/rework/task.md
  expected=("tasks/rework/task.md:" "names .oxlintrc.json, a studio-owned file")
}

# The template's versions may move, so each case sets one place to a version
# no release has.
replace() {
  sed -i.bak "s|$2|$3|" "$1"
  rm "$1.bak"
}
allow_no_node_version() { rm -f template/.node-version; }
fault_mise_node_behind() {
  replace template/mise.toml '^node = .*' 'node = "0.0.1"'
  expected=("pins node at '0.0.1', but package.json's engines says")
}
fault_mise_pnpm_behind() {
  replace template/mise.toml '^pnpm = .*' 'pnpm = "0.0.1"'
  expected=("pins pnpm at '0.0.1', but package.json's engines says"
    "pins pnpm at '0.0.1', but package.json's packageManager says")
}
fault_package_manager_differs() {
  replace template/package.json '"pnpm@[^"]*"' '"pnpm@0.0.1"'
  expected=("but package.json's packageManager says '0.0.1'")
}
fault_node_version_differs() {
  echo 0.0.1 >template/.node-version
  expected=("but .node-version says '0.0.1'")
}
fault_mise_node_not_exact() {
  # A range on both sides agrees, and still isn't a pin.
  replace template/mise.toml '^node = .*' 'node = "26"'
  replace template/package.json '"node": "[^"]*"' '"node": "26"'
  rm -f template/.node-version
  expected=("has no exact 'node = ")
}
fault_mise_pnpm_missing() {
  drop template/mise.toml '^pnpm = '
  expected=("has no exact 'pnpm = ")
}

fresh_copy() {
  rm -rf "$work/tree"
  mkdir -p "$work/tree/template/.github"
  cp -R "$studio_root/scripts" "$studio_root/tasks" "$studio_root/standards" "$studio_root/.github" "$work/tree/"
  cp -R "$studio_root/template/.github/workflows" "$work/tree/template/.github/"
  cp "$studio_root/template/mise.toml" "$studio_root/template/package.json" "$work/tree/template/"
  [[ ! -f "$studio_root/template/.node-version" ]] || cp "$studio_root/template/.node-version" "$work/tree/template/"
  cd "$work/tree"
}

if (($# > 0)); then
  cases=("$@")
fi
for case in "${cases[@]}"; do
  if ! declare -F "$case" >/dev/null; then
    echo "No case named $case." >&2
    exit 2
  fi
done

wrong=0

fresh_copy
if output="$(bash "$check" "$work/tree" 2>&1)"; then
  echo "ok     clean copy passes"
else
  echo "WRONG  clean copy fails:"
  echo "$output"
  exit 1
fi

for case in "${cases[@]}"; do
  fresh_copy
  expected=()
  # Called directly, not in $(...), so a failed edit stops the script.
  "$case"
  if output="$(bash "$check" "$work/tree" 2>&1)"; then
    if [[ "$case" == allow_* ]]; then
      echo "ok     $case"
    else
      echo "WRONG  $case: the check passed"
      wrong=1
    fi
    continue
  fi
  if [[ "$case" == allow_* ]]; then
    echo "WRONG  $case: the check failed:"
    echo "$output"
    wrong=1
    continue
  fi
  missing=""
  for want in ${expected[@]+"${expected[@]}"}; do
    [[ "$output" == *"$want"* ]] || missing="$want"
  done
  if [[ -n "$missing" ]]; then
    echo "WRONG  $case: the check failed without naming '$missing':"
    echo "$output"
    wrong=1
  else
    echo "ok     $case"
  fi
done

exit $wrong
