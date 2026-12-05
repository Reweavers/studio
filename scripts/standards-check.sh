#!/usr/bin/env bash
#
# Checks the standards index against the files in standards/: every standard
# is listed in README.md, every listing has a file, and each file has a
# **Rule.**, a **Why.** and a **Source.** line with text after the label.
#
# It catches drift between the index and the files. Whether a standard is any
# good is the human's call, not this script's.
#
# Usage: scripts/standards-check.sh [standards-dir]   (default: standards/)

set -euo pipefail

dir="${1:-$(cd "$(dirname "$0")/.." && pwd)/standards}"
cd "$dir"

problems=()

if [[ ! -f README.md ]]; then
  echo "$dir: no README.md, the standards index" >&2
  exit 1
fi

# The standards the index links to (local .md files, not other links), one
# per line. An index that lists none leaves it empty.
listed="$({ grep -oE '\]\([^):/]+\.md\)' README.md || true; } | sed -E 's/^\]\((.*)\)$/\1/' | sort -u)"

for file in *.md; do
  [[ "$file" == README.md ]] && continue
  if ! grep -qxF "$file" <<<"$listed"; then
    problems+=("$file: not listed in README.md")
  fi
  # One of each part, each with text after its label: one rule per file.
  for part in Rule Why Source; do
    count="$(grep -cE "^\*\*$part\.\*\* +[^ ]" "$file" || true)"
    if [[ "$count" != 1 ]]; then
      problems+=("$file: needs one **$part.** line with text, has $count")
    fi
  done
done

while IFS= read -r file; do
  [[ -z "$file" ]] && continue
  if [[ ! -f "$file" ]]; then
    problems+=("README.md: lists $file, which does not exist")
  fi
done <<<"$listed"

if ((${#problems[@]} > 0)); then
  printf '%s\n' "${problems[@]}" >&2
  exit 1
fi
echo "standards: index and files agree"
