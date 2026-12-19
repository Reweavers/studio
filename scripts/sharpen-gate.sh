#!/usr/bin/env bash
#
# Sharpen's gate: whether a run goes ahead, and from when it gathers.
# Model-free, and it reads and posts nothing: the workflow reads the PRs.
#
# Usage:
#   scripts/sharpen-gate.sh --event EVENT --actor LOGIN --rerun-by LOGIN \
#     --human LOGIN --app LOGIN --paused VALUE --prs FILE
#
# --prs is the studio repo's PRs from `studio/sharpen`, every state, as a
# JSON list of { "number", "state": "open" | "closed", "author", "head",
# "fork": whether the branch is in another repo, "created", "body" }.
#
# A run goes ahead only on the clock, or on a dispatch by the human or the
# studio app, with STUDIO_PAUSED unset and no sharpen PR open: a run skips
# while the previous one is open. "Covered until" is the time the newest
# sharpen PR the studio app opened carries in its body's first line,
# `<!-- studio:sharpen-covered-until <time> -->`, whether it is open,
# merged or closed unmerged: it moves forward only when a sharpen PR opens.
#
# Prints, for $GITHUB_OUTPUT:
#   decision=run|skip
#   reason=<why, one line>
#   since=<"covered until": empty for none, so everything>   (on run)

set -euo pipefail

die() { printf 'error: %s\n' "$1" >&2; exit 1; }

event="" actor="" rerun_by="" human="" app="" paused="" prs=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --event) event="$2" ;;
    --actor) actor="$2" ;;
    --rerun-by) rerun_by="$2" ;;
    --human) human="$2" ;;
    --app) app="$2" ;;
    --paused) paused="$2" ;;
    --prs) prs="$2" ;;
    *) die "unknown argument: $1" ;;
  esac
  shift 2 || die "$1 needs a value"
done
[[ -f "$prs" ]] || die "usage: see the comment at the top of $0"
jq -e 'type == "array"' "$prs" >/dev/null 2>&1 || die "--prs isn't a JSON list"

# shellcheck source=lib/logins.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/logins.sh"

skip() {
  echo "decision=skip"
  echo "reason=$1"
  exit 0
}

studio() { is "$1" "$human" || is "$1" "$app"; }

# The actor check. A scheduled run is the clock's own, from main, whoever
# last edited its file; a dispatch by hand, or its re-run, must be the
# human's or the studio app's.
case "$event" in
  schedule) ;;
  workflow_dispatch)
    if ! studio "$actor" || ! studio "$rerun_by"; then
      skip "${actor:-nobody} (run by ${rerun_by:-nobody}) is neither the human nor the studio app."
    fi ;;
  *) skip "Sharpen doesn't start on a ${event:-missing} event." ;;
esac

[[ -z "$paused" ]] || skip "STUDIO_PAUSED is set: the human has taken the subscription's limits back."

# Any open PR from the studio repo's own branch holds the run, whoever opened
# it: the next one would force-push over it. A fork's branch of that name is
# another branch, so nobody outside can hold sharpen.
open="$(jq -r '[.[] | select(.head == "studio/sharpen" and .state == "open" and .fork != true) | "#\(.number)"] | join(", ")' "$prs")"
[[ -z "$open" ]] || skip "The sharpen PR $open is still open: this run skips until the human merges or closes it."

# "Covered until": the time in the newest sharpen PR the studio app opened,
# open or not, merged or not. Anyone can type the marker, so only the app's
# PRs count; one whose marker is gone or garbled is passed over, so the one
# before it counts and no input is lost.
last="$(jq -r --arg app "$(bare "$app")" '
  [.[] | select(.head == "studio/sharpen" and $app != ""
          and ((.author // "") | ascii_downcase | sub("\\[bot\\]$"; "")) == $app)
       | ((.body // "") | capture("^<!-- studio:sharpen-covered-until (?<t>[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z) -->").t // null) as $t
       | select($t != null) | {number, created, t: $t}]
  | sort_by(.created, .number) | last // empty | "\(.number)\t\(.t)"' "$prs")"
number="" covered=""
[[ -z "$last" ]] || IFS=$'\t' read -r number covered <<<"$last"

echo "decision=run"
if [[ -z "$covered" ]]; then
  echo "reason=No sharpen PR the studio app opened says what it covered: gathers everything."
  echo "since="
else
  echo "reason=Gathers what came after $covered, which the sharpen PR #$number covered."
  echo "since=$covered"
fi
