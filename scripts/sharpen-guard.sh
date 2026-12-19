#!/usr/bin/env bash
#
# Sharpen's posting step refuses the model's commits unless they are a
# straight line on top of main, one per proposal, touching only what sharpen
# may change: standards/*.md, the review task definition, the template but
# its .github/ (no model changes CI, and the posting token couldn't push
# it), and scripts/template-faults.sh. Model-free.
#
# The step remakes each commit's whole tree on top of main, so a commit that
# doesn't descend from main, such as an orphan, would carry every file it
# holds into the PR. And each commit's own paths are judged, not the sum:
# the human may drop any commit, so a change a later one undoes still counts.
#
# Usage, from the studio repo's root:
#   scripts/sharpen-guard.sh --base REV --head REV --commits N
#
#   --base     the commit of main the harness started from
#   --head     the model's last commit
#   --commits  how many commits the harness counted
#
# Prints one line per breach and exits 1 if there is any, 0 if none.

set -euo pipefail

die() { printf 'error: %s\n' "$1" >&2; exit 2; }

base="" head="" commits=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --base) base="$2" ;;
    --head) head="$2" ;;
    --commits) commits="$2" ;;
    *) die "unknown argument: $1" ;;
  esac
  shift 2 || die "$1 needs a value"
done
[[ -n "$base" && -n "$head" && "$commits" =~ ^[0-9]+$ ]] || die "usage: $0 --base REV --head REV --commits N"
git rev-parse -q --verify "$base^{commit}" >/dev/null || die "no commit $base"
git rev-parse -q --verify "$head^{commit}" >/dev/null || die "no commit $head"

breaches=0
breach() {
  printf '%s\n' "$1"
  breaches=$((breaches + 1))
}

git merge-base --is-ancestor "$base" "$head" || breach "the commits aren't on top of main"

count="$(git rev-list --count "$base..$head")"
((count == commits)) || breach "$count commits on top of main, not $commits"

# With main an ancestor and one parent each, the commits are a straight
# line from main. --root: without it, diff-tree lists nothing for a commit
# with no parent.
for commit in $(git rev-list --reverse "$base..$head"); do
  short="${commit:0:7}"
  parents="$(git rev-list --parents -n 1 "$commit" | wc -w)"
  ((parents == 2)) || breach "$short: has $((parents - 1)) parents, not 1"
  # -m: a merge's paths against each parent, which diff-tree leaves out too.
  paths="$(git diff-tree --root -m --no-commit-id --no-renames --name-only -r "$commit" | sort -u)"
  while IFS= read -r path; do
    case "$path" in
      '') ;;
      template/.github/*) breach "$short: $path: the template's CI, which no model may change" ;;
      template/* | tasks/review/task.md | scripts/template-faults.sh) ;;
      *)
        [[ "$path" =~ ^standards/[^/]+\.md$ ]] ||
          breach "$short: $path: outside what sharpen may change" ;;
    esac
  done <<<"$paths"
done

((breaches == 0)) || exit 1
echo "$count commits on top of main, only in what sharpen may change."
