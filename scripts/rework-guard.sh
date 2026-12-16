#!/usr/bin/env bash
#
# Rework's posting step refuses a commit no model may write: one that adds a
# line to an exception list, adds an exemption, or changes a workflow or a
# studio-owned file (scripts/studio-owned.txt, beside this script, which the
# checks job's ratchet verdict reads too: a commit it would fail after the
# push would leave the PR red with nobody handed it). Model-free. Removing
# a listing, or an exemption, is allowed; so is editing an exemption's
# reason, which grants nothing new.
#
# Usage, from the project's root:
#   scripts/rework-guard.sh --base REV --head REV
#
#   --base  the PR's head the rework run started from
#   --head  the rework commit
#
# Exception lists and exemptions (ADR 0004):
#   checks/exceptions/<check>.txt  one path from the project root per line
#   checks/exemptions/<check>.md   the project's opt-out of <check>
#
# Prints one line per breach and exits 1 if there is any, 0 if none. The
# paths are the model's: a comment should give a count, and leave the
# names to the run's log.

set -euo pipefail

STUDIO_OWNED=()
while IFS= read -r line; do
  [[ -z "$line" || "$line" == '#'* ]] || STUDIO_OWNED+=("$line")
done <"$(dirname "${BASH_SOURCE[0]}")/studio-owned.txt"

die() { printf 'error: %s\n' "$1" >&2; exit 2; }

base="" head=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --base) base="$2" ;;
    --head) head="$2" ;;
    *) die "unknown argument: $1" ;;
  esac
  shift 2 || die "$1 needs a value"
done
[[ -n "$base" && -n "$head" ]] || die "usage: $0 --base REV --head REV"
git rev-parse -q --verify "$base^{commit}" >/dev/null || die "no commit $base"
git rev-parse -q --verify "$head^{commit}" >/dev/null || die "no commit $head"

breaches=0
breach() {
  printf '%s\n' "$1"
  breaches=$((breaches + 1))
}

# files_in REV DIR SUFFIX: the names, less SUFFIX, of DIR's files at REV.
files_in() { git ls-tree --name-only "$1" "$2/" | sed -n "s|^$2/\(.*\)$3\$|\1|p"; }

# list_at REV CHECK: CHECK's exception list at REV, one path per line.
list_at() { { git show "$1:checks/exceptions/$2.txt" 2>/dev/null || true; } | sed '/^[[:space:]]*$/d' | sort -u; }

for check in $(files_in "$head" checks/exceptions '\.txt'); do
  while IFS= read -r path; do
    if [[ -n "$path" ]]; then breach "$path: added to $check's exception list, which no model may do"; fi
  done < <(comm -13 <(list_at "$base" "$check") <(list_at "$head" "$check"))
done

for check in $(files_in "$head" checks/exemptions '\.md'); do
  git cat-file -e "$base:checks/exemptions/$check.md" 2>/dev/null ||
    breach "checks/exemptions/$check.md: an exemption added, which no model may do"
done

touched="$(git diff --name-only --no-renames "$base" "$head")"
while IFS= read -r path; do
  if [[ "$path" == .github/workflows/* ]]; then
    breach "$path: a workflow changed, which no model may do"
  elif printf '%s\n' "${STUDIO_OWNED[@]}" | grep -qxF "$path"; then
    breach "$path: studio-owned, which no model may change"
  fi
done <<<"$touched"

((breaches == 0)) || exit 1
echo "No exception-list line, exemption, workflow or studio-owned file added or changed."
