#!/usr/bin/env bash
#
# The upgrade's follow step for the studio-owned files. Model-free. It makes
# each studio-owned file in the project, the current directory, match the
# template's file of the same path, and removes one the template lacks. Then
# it writes the stamp: this studio at this commit. Nothing else is touched.
#
# Usage, from the project's root:
#   upgrade-follow.sh --template DIR --studio OWNER/REPO --commit SHA
#
#   --template  the studio repo's template/ at the commit the project follows
#   --studio    the studio repo, as the stamp names it
#   --commit    that studio commit, the stamp's new commit
#
# Prints one line per file it changed, `added`, `changed` or `removed` and the
# path, the stamp last. With every studio-owned file already the template's,
# it prints nothing and leaves the stamp alone: the project is up to date,
# whatever commit its stamp names. Exits 0 either way, 2 on bad usage.

set -euo pipefail

STAMP=.github/studio-stamp.json

die() {
  printf 'error: %s\n' "$1" >&2
  exit 2
}

template='' studio='' commit=''
while (($# > 0)); do
  (($# >= 2)) || die "$1 needs a value"
  case "$1" in
    --template) template="$2" ;;
    --studio) studio="$2" ;;
    --commit) commit="$2" ;;
    *) die "unknown argument: $1" ;;
  esac
  shift 2
done
[[ -d "$template" ]] || die "--template must be a directory"
[[ -n "$studio" && -n "$commit" ]] || die "--studio and --commit are required"

# Every studio-owned path but the stamp, which the template doesn't hold.
owned=()
while IFS= read -r line; do
  [[ -z "$line" || "$line" == '#'* || "$line" == "$STAMP" ]] || owned+=("$line")
done <"$(dirname "${BASH_SOURCE[0]}")/studio-owned.txt"

# same FILE FILE: the same bytes and the same executable bit, which is all of
# a file's mode that git keeps.
same() {
  cmp -s "$1" "$2" && { [[ -x "$1" ]] && [[ -x "$2" ]] || { [[ ! -x "$1" ]] && [[ ! -x "$2" ]]; }; }
}

changed=0
for path in "${owned[@]}"; do
  from="$template/$path"
  if [[ -f "$from" ]]; then
    if [[ ! -f "$path" ]]; then
      echo "added $path"
    elif same "$from" "$path"; then
      continue
    else
      echo "changed $path"
    fi
    mkdir -p "$(dirname "$path")"
    rm -f "$path"
    cp -p "$from" "$path"
    changed=1
  elif [[ -e "$path" ]]; then
    rm -f "$path"
    echo "removed $path"
    changed=1
  fi
done

if ((changed)); then
  if [[ -f "$STAMP" ]]; then echo "changed $STAMP"; else echo "added $STAMP"; fi
  mkdir -p "$(dirname "$STAMP")"
  # As the setup script writes it.
  jq -n --arg studio "$studio" --arg commit "$commit" \
    '{studio: $studio, commit: $commit}' >"$STAMP"
fi
