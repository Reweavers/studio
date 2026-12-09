#!/usr/bin/env bash
#
# The diff an automated review's harness step reads: the PR's changes from
# BASE to HEAD without lockfiles, generated files or pure pin bumps, which
# say nothing a reviewer can judge. Model-free: the workflow runs it before
# the harness step and hands the model its output.
#
# - A lockfile is any pnpm, npm, yarn or bun lockfile, at any depth.
# - A generated file is one .gitattributes marks `linguist-generated`.
# - A pure pin bump is a package.json whose only changes are the
#   versions of entries it already had, in the same places (a dependency,
#   or `packageManager`),
#   or a .node-version or .nvmrc that holds only a version before and after.
#
# It prints the files it left out, each with its reason, then the diff of the
# rest.
#
# Usage: scripts/review-diff.sh BASE HEAD   (in the project's checkout)

set -euo pipefail

[[ $# -eq 2 ]] || { echo "usage: $0 BASE HEAD" >&2; exit 1; }
base="$1" head="$2"

# A version as package.json pins one: 1.2.3, ^1.2.3, pnpm@10.1.0, v22.
VERSION='^((pnpm|npm|yarn|bun)@)?[~^]?v?[0-9][0-9A-Za-z.+-]*$'

# pin_bump PATH: whether PATH's change is a pure pin bump.
pin_bump() {
  local path="$1"
  case "$(basename "$path")" in
    package.json)
      # The same entries at the same places before and after, and every value
      # that changed is a version on both sides.
      jq -n -e --arg version "$VERSION" \
        --argjson before "$(git show "$base:$path" 2>/dev/null || echo null)" \
        --argjson after "$(git show "$head:$path" 2>/dev/null || echo null)" '
          def leaves: [paths(scalars) as $p | {path: $p, value: getpath($p)}];
          ($before | type) == "object" and ($after | type) == "object"
          and ([$before | leaves[].path] == [$after | leaves[].path])
          and ([$before | leaves[]] | length) > 0
          and ([$before | leaves[]] as $b | [$after | leaves[]] as $a
               | [range(0; $b | length) | select($b[.].value != $a[.].value)
                  | [$b[.].value, $a[.].value]]
               | length > 0 and all(.[]; all(.[]; type == "string" and test($version))))
        ' >/dev/null
      ;;
    .node-version | .nvmrc)
      local before after
      before="$(git show "$base:$path" 2>/dev/null || true)"
      after="$(git show "$head:$path" 2>/dev/null || true)"
      grep -qxE '[[:space:]]*v?[0-9][0-9.]*[[:space:]]*' <<<"$before" &&
        grep -qxE '[[:space:]]*v?[0-9][0-9.]*[[:space:]]*' <<<"$after" &&
        [[ "$(grep -c . <<<"$before")" == 1 && "$(grep -c . <<<"$after")" == 1 ]]
      ;;
    *) return 1 ;;
  esac
}

kept=()
left_out=""
while IFS= read -r -d '' path; do
  reason=""
  case "$(basename "$path")" in
    pnpm-lock.yaml | package-lock.json | npm-shrinkwrap.json | yarn.lock | bun.lock | bun.lockb)
      reason=lockfile ;;
  esac
  if [[ -z "$reason" ]]; then
    generated="$(git check-attr linguist-generated -- "$path" | sed 's/.*: //')"
    [[ "$generated" == set || "$generated" == true ]] && reason="generated"
  fi
  if [[ -z "$reason" ]] && pin_bump "$path"; then
    reason="pin bump"
  fi
  if [[ -n "$reason" ]]; then
    left_out+="- $path ($reason)"$'\n'
  else
    kept+=(":(literal)$path")
  fi
done < <(git diff --no-renames --name-only -z "$base" "$head")

if [[ -n "$left_out" ]]; then
  echo "Left out of this diff, with nothing to review:"
  printf '%s' "$left_out"
  echo
fi
if [[ ${#kept[@]} -gt 0 ]]; then
  git diff --no-renames "$base" "$head" -- "${kept[@]}"
else
  echo "Nothing else changed."
fi
