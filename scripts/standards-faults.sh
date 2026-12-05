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

faults=(unlisted dangling rule why source rule_twice)

# Each fault is one small edit to $standard, the first standard on the clean
# copy, and sets $expected to what the check's output must name.
fault_unlisted() {
  # A standard nobody added to the index.
  cp "$standard" unlisted-standard.md
  expected="unlisted-standard.md: not listed"
}
fault_dangling() {
  # An index entry whose file is gone.
  rm "$standard"
  expected="lists $standard"
}
drop_part() {
  sed -i.bak "/^\*\*$1\.\*\*/d" "$standard"
  rm "$standard.bak"
  expected="$standard: needs one **$1.**"
}
fault_rule() { drop_part Rule; }
fault_why() { drop_part Why; }
fault_source() {
  # The label is there but says nothing.
  sed -i.bak 's/^\*\*Source\.\*\*.*/**Source.**/' "$standard"
  rm "$standard.bak"
  expected="$standard: needs one **Source.**"
}
fault_rule_twice() {
  # Two rules in one file.
  printf '\n**Rule.** A second rule.\n' >>"$standard"
  expected="$standard: needs one **Rule.**"
}

fresh_copy() {
  rm -rf "$work/standards"
  cp -R "$studio_root/standards" "$work/standards"
  cd "$work/standards"
  standard="$(find . -maxdepth 1 -name '*.md' ! -name README.md | sed 's|^\./||' | sort | head -n1)"
  [[ -n "$standard" ]] || {
    echo "No standard in standards/ to make faults with." >&2
    exit 1
  }
}

if (($# > 0)); then
  faults=("$@")
fi
for fault in "${faults[@]}"; do
  if ! declare -F "fault_$fault" >/dev/null; then
    echo "No fault named $fault." >&2
    exit 2
  fi
done

wrong=0

fresh_copy
if output="$(bash "$check" "$work/standards" 2>&1)"; then
  echo "ok     clean copy passes"
else
  echo "WRONG  clean copy fails:"
  echo "$output"
  exit 1
fi

for fault in "${faults[@]}"; do
  fresh_copy
  # Called directly, not in $(...), so a failed edit stops the script.
  "fault_$fault"
  if output="$(bash "$check" "$work/standards" 2>&1)"; then
    echo "WRONG  $fault: the check passed"
    wrong=1
  elif [[ "$output" != *"$expected"* ]]; then
    echo "WRONG  $fault: the check failed without naming '$expected':"
    echo "$output"
    wrong=1
  else
    echo "ok     $fault"
  fi
done

exit $wrong
