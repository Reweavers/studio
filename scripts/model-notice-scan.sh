#!/usr/bin/env bash
#
# The model-change notice's scan: reads Claude Code's changelog for the
# lines, in releases after the last covered one, that name a model or a
# default model, and writes the quote the "Revisit the model pin" issue
# carries. Model-free, and it reads and posts nothing: the workflow does
# both.
#
# Usage:
#   scripts/model-notice-scan.sh --changelog FILE --since VERSION --quote OUT
#
# FILE is the changelog as Claude Code keeps it: a `## <version>` heading
# per release, newest first. VERSION is the newest release the issue has
# covered so far. It prints, for $GITHUB_OUTPUT:
#   covered=<the changelog's newest version>
#   matched=<lines found>
# and writes the quote to OUT only when it found some.

set -euo pipefail

die() { printf 'error: %s\n' "$1" >&2; exit 1; }

changelog="" since="" quote=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --changelog) changelog="$2" ;;
    --since) since="$2" ;;
    --quote) quote="$2" ;;
    *) die "unknown argument: $1" ;;
  esac
  shift 2 || die "$1 needs a value"
done

version_re='^[0-9]+(\.[0-9]+)*$'
[[ -n "$changelog" && -f "$changelog" ]] || die "no changelog at '$changelog'"
[[ "$since" =~ $version_re ]] || die "--since must be a version, such as 2.1.300, not '$since'"
[[ -n "$quote" ]] || die "--quote is required"

# The newest release. None means the changelog's format changed, and a scan
# that found nothing would hide it.
covered="$(awk '/^## [0-9]+(\.[0-9]+)*$/ { print $2; exit }' "$changelog")"
[[ -n "$covered" ]] || die "the changelog has no \`## <version>\` heading: has its format changed?"

tmp="$(mktemp "${TMPDIR:-/tmp}/model-notice-scan.XXXXXX")"
trap 'rm -f "$tmp" "$tmp.count"' EXIT

# Each matching line of a release newer than --since, under its version,
# in a block where nothing renders: no Markdown, no @mention, no #reference.
# The lines past BUDGET characters are counted and left out, so the quote
# with its intro stays under GitHub's 65,536 characters for a comment.
awk -v since="$since" -v budget=60000 -v counted="$tmp.count" '
  # newer(A, B): A is a later version than B, comparing each dotted part
  # as a number.
  function newer(a, b,    x, y, n, m, i) {
    n = split(a, x, "."); m = split(b, y, ".")
    for (i = 1; i <= (n > m ? n : m); i++) {
      if (x[i] + 0 > y[i] + 0) return 1
      if (x[i] + 0 < y[i] + 0) return 0
    }
    return 0
  }
  /^## / { version = $2; take = newer(version, since); next }
  # A model change: a family name, a model id, or "default" beside "model".
  {
    line = tolower($0)
    model = line ~ /(^|[^a-z])(opus|sonnet|haiku|fable)([^a-z]|$)/ ||
      line ~ /(^|[^a-z])claude-[a-z]+-[0-9]/ ||
      (line ~ /(^|[^a-z])default([^a-z]|$)/ && line ~ /(^|[^a-z])models?([^a-z]|$)/)
  }
  take && model {
    count++
    if (used + length($0) > budget) { left++; next }
    if (version != shown) {
      if (shown != "") print "~~~~\n"
      print "**" version "**\n~~~~text"
      shown = version
      used += length(version) + 16
    }
    print
    used += length($0) + 1
  }
  END {
    if (shown != "") print "~~~~"
    if (left) print "\n" left " more lines not quoted: https://github.com/anthropics/claude-code/blob/main/CHANGELOG.md"
    print count + 0 > counted
  }
' "$changelog" >"$tmp"
matched="$(cat "$tmp.count")"

echo "covered=$covered"
echo "matched=$matched"
if ((matched > 0)); then
  {
    printf 'Releases after %s, up to %s, name a model or a default model:\n\n' "$since" "$covered"
    cat "$tmp"
    printf '\n<!-- studio:model-pin covered=%s -->\n' "$covered"
  } >"$quote"
fi
