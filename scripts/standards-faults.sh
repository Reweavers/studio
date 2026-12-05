#!/usr/bin/env bash
#
# Proves that scripts/standards-check.sh catches drift between the standards
# index and the files in standards/.
#
# Copies standards/ to a scratch directory, runs the check on the clean copy
# (which must pass), then makes one deliberate fault at a time on a fresh copy
# and checks that the check exits non-zero and names the fault.
#
# Usage: scripts/standards-faults.sh [fault ...]   (default: every fault)

set -euo pipefail

studio_root="$(cd "$(dirname "$0")/.." && pwd)"
check="$studio_root/scripts/standards-check.sh"
work="$(mktemp -d "${TMPDIR:-/tmp}/standards-faults.XXXXXX")"
trap 'rm -rf "$work"' EXIT

faults=(unlisted dangling rule why source)

# The first standard the index lists, so each fault has a file to break.
first_standard() {
  grep -oE '\]\([^):/]+\.md\)' README.md | head -n1 | sed -E 's/^\]\((.*)\)$/\1/'
}

# Each fault is one small edit, and the word the check's output must contain.
fault_unlisted() {
  # A standard nobody added to the index.
  cp "$(first_standard)" unlisted-standard.md
  echo "unlisted-standard.md"
}
fault_dangling() {
  # An index entry whose file is gone.
  local file
  file="$(first_standard)"
  rm "$file"
  echo "$file"
}
fault_rule() {
  local file
  file="$(first_standard)"
  sed -i.bak '/^\*\*Rule\.\*\*/d' "$file" && rm "$file.bak"
  echo "Rule"
}
fault_why() {
  local file
  file="$(first_standard)"
  sed -i.bak '/^\*\*Why\.\*\*/d' "$file" && rm "$file.bak"
  echo "Why"
}
fault_source() {
  # The label is there but says nothing.
  local file
  file="$(first_standard)"
  sed -i.bak 's/^\*\*Source\.\*\*.*/**Source.**/' "$file" && rm "$file.bak"
  echo "Source"
}

fresh_copy() {
  rm -rf "$work/standards"
  cp -R "$studio_root/standards" "$work/standards"
  cd "$work/standards"
}

wrong=0

fresh_copy
if output="$(bash "$check" "$work/standards" 2>&1)"; then
  echo "ok     clean copy passes"
else
  echo "WRONG  clean copy fails:"
  echo "$output"
  exit 1
fi

if (($# > 0)); then
  faults=("$@")
fi

for fault in "${faults[@]}"; do
  fresh_copy
  expected="$("fault_$fault")"
  if output="$(bash "$check" "$work/standards" 2>&1)"; then
    echo "WRONG  $fault: the check passed"
    wrong=1
  elif [[ "$output" != *"$expected"* ]]; then
    echo "WRONG  $fault: the check failed without naming $expected:"
    echo "$output"
    wrong=1
  else
    echo "ok     $fault"
  fi
done

exit $wrong
