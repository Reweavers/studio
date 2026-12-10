#!/usr/bin/env bash
#
# Proves that the model-change notice's scan, scripts/model-notice-scan.sh,
# finds what counts as a model change, run locally with no GitHub: a
# changelog and the last covered version in, the quoted lines and the new
# covered version out. It misses the changelog's format changing beyond a
# missing version heading, and the issue itself: open once, then add to.
#
# Each case writes $work/CHANGELOG.md, or keeps the default one below, and
# sets:
#
# - $since: the last covered version (default 2.1.10);
# - $covered: the covered version the scan must print (default 2.1.12);
# - $matched: the number of lines it must find (default 0);
# - $expected and $unexpected: text the quote must, and must not, contain;
# - $refuse: set to make the scan's refusal the case's pass, with $expected
#   in its message.
#
# Usage: scripts/model-notice-faults.sh [case ...]   (default: every case)

set -euo pipefail

studio_root="$(cd "$(dirname "$0")/.." && pwd)"
scan="$studio_root/scripts/model-notice-scan.sh"
work="$(mktemp -d "${TMPDIR:-/tmp}/model-notice-faults.XXXXXX")"
trap 'rm -rf "$work"' EXIT

cases=(
  allow_nothing_new model_name_quoted older_since_quotes_more
  default_model_quoted default_elsewhere_not_quoted model_id_quoted
  versions_compared_as_numbers quote_records_covered long_quote_cut
  refuse_no_version_heading refuse_bad_since
)

# changelog: the default changelog, newest release first, three releases
# after 2.1.10 and nothing in them about a model.
changelog() {
  cat >"$work/CHANGELOG.md" <<'EOF'
# Changelog

## 2.1.12

- Fixed a freeze when a hook prints nothing

## 2.1.11

- Added `--quiet` to `claude doctor`

## 2.1.10

- Changed the default model to Sonnet 9

## 2.1.9

- Added Opus 9
EOF
}

# add VERSION LINE: add LINE to VERSION's release in the changelog.
add() {
  awk -v v="## $1" -v line="$2" '{ print } $0 == v { getline; print; print line }' \
    "$work/CHANGELOG.md" >"$work/next.md" && mv "$work/next.md" "$work/CHANGELOG.md"
}

# ── Cases ──────────────────────────────────────────────────────────────────

# Releases after the covered one say nothing about a model: no quote, and
# the covered version moves to the newest.
case_allow_nothing_new() {
  :
}

# A release after the covered one names a model: quoted under its version,
# in a block where nothing in it renders.
case_model_name_quoted() {
  add 2.1.11 '- Added Haiku 9.1 to `/model`'
  matched=1
  expected='**2.1.11**
~~~~text
- Added Haiku 9.1 to `/model`
~~~~'
}

# Started from an older version, as #10's first deliberate fault is: the releases
# since then are quoted, newest first, each under its own version.
case_older_since_quotes_more() {
  since='2.1.8'
  matched=2
  expected='**2.1.10**
~~~~text
- Changed the default model to Sonnet 9
~~~~

**2.1.9**
~~~~text
- Added Opus 9
~~~~'
}

# "default" counts when the line is about a model, even with no name.
case_default_model_quoted() {
  add 2.1.12 '- Changed `--model default` to pick the newest model your plan allows'
  matched=1
  expected='- Changed `--model default` to pick'
}
case_default_elsewhere_not_quoted() {
  add 2.1.12 '- Changed the default permission mode to ask'
  add 2.1.11 '- Remote Control is now on by default'
}

# A model id names a family the scan doesn't know yet.
case_model_id_quoted() {
  add 2.1.12 '- Added `claude-quill-1-0`'
  matched=1
}

# 2.1.100 is newer than 2.1.99, though it sorts before it as text.
case_versions_compared_as_numbers() {
  cat >"$work/CHANGELOG.md" <<'EOF'
## 2.1.100

- Added Opus 10

## 2.1.99

- Added Sonnet 10
EOF
  since='2.1.99' covered='2.1.100' matched=1
  expected='- Added Opus 10'
  unexpected='Sonnet 10'
}

# The quote says what it covers, and records the covered version where the
# next run reads it back.
case_quote_records_covered() {
  add 2.1.11 '- Added Haiku 9.1'
  matched=1
  expected='Releases after 2.1.10, up to 2.1.12, name a model or a default model:'
  unexpected='<!-- studio:model-pin covered=2.1.10 -->'
}

# A quote that would pass GitHub's 65,536-character limit for a comment
# stops short of it and says how many lines it left out. Every line counts.
case_long_quote_cut() {
  local i
  for i in $(seq 1 400); do add 2.1.11 "- Fixed Opus $i: $(printf 'x%.0s' $(seq 1 200))"; done
  matched=400
  expected='more lines not quoted: https://github.com/anthropics/claude-code/blob/main/CHANGELOG.md'
}

# A changelog with no version heading is one whose format changed: the run
# fails, rather than finding nothing.
case_refuse_no_version_heading() {
  printf '# Changelog\n\n### v2.1.13 (2026-12-10)\n\n- Added Opus 9\n' >"$work/CHANGELOG.md"
  refuse=yes
  expected='no `## <version>` heading'
}
case_refuse_bad_since() {
  since='latest'
  refuse=yes
  expected='--since must be a version'
}

# ── Running them ───────────────────────────────────────────────────────────

if (($# > 0)); then cases=("$@"); fi

indent() { sed "s/^/       /"; }

wrong=0
for name in "${cases[@]}"; do
  changelog
  rm -f "$work/quote.md"
  since='2.1.10' covered='2.1.12' matched=0 expected='' unexpected='' refuse=''
  "case_$name"

  problems=()
  status=0
  output="$(bash "$scan" --changelog "$work/CHANGELOG.md" --since "$since" --quote "$work/quote.md" 2>&1)" ||
    status=$?

  if [[ -n "$refuse" ]]; then
    if ((status == 0)); then
      problems+=("the scan accepted it")
    elif [[ "$output" != *"$expected"* ]]; then
      problems+=("it refused, but without: $expected"$'\n'"$output")
    fi
  elif ((status != 0)); then
    problems+=("the scan broke (exit $status):"$'\n'"$output")
  else
    [[ "$output" == *"covered=$covered"* ]] || problems+=("it didn't print covered=$covered:"$'\n'"$output")
    [[ "$output" == *"matched=$matched"* ]] || problems+=("it didn't print matched=$matched:"$'\n'"$output")
    if ((matched == 0)); then
      [[ ! -e "$work/quote.md" ]] || problems+=("it wrote a quote, with nothing matched")
    else
      quote="$(cat "$work/quote.md" 2>/dev/null || true)"
      [[ -n "$quote" ]] || problems+=("it wrote no quote")
      [[ -z "$expected" || "$quote" == *"$expected"* ]] || problems+=("the quote lacks: $expected")
      [[ -z "$unexpected" || "$quote" != *"$unexpected"* ]] || problems+=("the quote holds: $unexpected")
      [[ "$quote" == *"<!-- studio:model-pin covered=$covered -->"* ]] || problems+=("the quote doesn't record covered=$covered")
      ((${#quote} < 65536)) || problems+=("the quote is ${#quote} characters, too long for a comment")
    fi
  fi

  if ((${#problems[@]} == 0)); then
    echo "ok     $name"
  else
    echo "WRONG  $name:"
    printf '%s\n' "${problems[@]}" | indent
    if [[ -s "$work/quote.md" ]]; then echo "       quote, its first 20 lines:"; head -n 20 "$work/quote.md" | indent | indent; fi
    wrong=1
  fi
done

exit $wrong
